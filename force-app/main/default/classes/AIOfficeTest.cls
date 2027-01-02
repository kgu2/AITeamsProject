@IsTest
private class AIOfficeTest {
  private static final Datetime START = System.now().addMinutes(-10);
  private static final String PLAN = '{"schemaVersion":1,"startNode":"s","nodes":[{"id":"s","type":"start","transitions":{"success":"w"}},{"id":"w","type":"agent","label":"Write it","agentKey":"office_writer","transitions":{"success":"c","failure":"no"}},{"id":"c","type":"agent","label":"Check it","agentKey":"office_gone","transitions":{"success":"yes","failure":"no"}},{"id":"yes","type":"end","outcome":"Completed"},{"id":"no","type":"end","outcome":"Failed"}]}';
  @TestSetup
  static void setup() {
    AIWorkflowTest.grant();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      AI_Workflow__c w = AIWorkflowTest.draft();
      insert w;
      AI_Agent__c agent = new AI_Agent__c(
        Name = 'Writer',
        Agent_Key__c = 'office_writer',
        Agent_Role__c = 'Developer',
        Provider__c = 'OpenAI',
        System_Prompt__c = 'Write.',
        Is_Active__c = true
      );
      insert agent;
      AI_Requirement__c q = new AI_Requirement__c(
        Name = 'Green card',
        Description__c = 'Synthetic',
        Priority__c = 'High',
        Workflow__c = w.Id
      );
      insert q;
      AIRunService.writing = true;
      AI_Run__c r = new AI_Run__c(
        Requirement__c = q.Id,
        Workflow__c = w.Id,
        Status__c = 'In Progress',
        Started_At__c = START,
        Total_Tokens__c = 40,
        Workflow_Snapshot__c = PLAN
      );
      insert as system r;
      insert as system new List<AI_Step_Run__c>{
        step(r, null, 'start', 1, 'Completed', null),
        step(
          r,
          agent.Id,
          'agent',
          2,
          'Completed',
          '{"rounds":1,"events":["Round 1 model · 10 ms · 40 tokens · 0 calls"]}'
        ),
        step(r, null, 'approval', 3, 'Waiting for Approval', 'not json')
      };
      AIRunService.writing = false;
    }
  }
  private static AI_Step_Run__c step(
    AI_Run__c r,
    Id agent,
    String type,
    Integer sequence,
    String status,
    String trace
  ) {
    return new AI_Step_Run__c(
      Run__c = r.Id,
      Agent__c = agent,
      Node_Key__c = 'n' + sequence,
      Node_Type__c = type,
      Sequence__c = sequence,
      Attempt_Number__c = 1,
      Status__c = status,
      Started_At__c = START.addSeconds(sequence),
      Tool_Trace__c = trace
    );
  }
  private static List<Map<String, Object>> rows(Object raw) {
    List<Map<String, Object>> result = new List<Map<String, Object>>();
    for (
      Object row : (List<Object>) JSON.deserializeUntyped(JSON.serialize(raw))
    )
      result.add((Map<String, Object>) row);
    return result;
  }
  @IsTest
  static void showsTeamAndStepsInOrder() {
    List<Map<String, Object>> builds = rows(AIOfficeController.builds());
    Assert.areEqual(1, builds.size());
    Assert.areEqual('Green card', builds[0].get('name'));
    Map<String, Object> d = AIOfficeController.watch((Id) builds[0].get('id'));
    Assert.areEqual('In Progress', d.get('status'));
    Assert.isNotNull(d.get('now'));
    List<Map<String, Object>> team = rows(d.get('team'));
    Assert.areEqual(2, team.size());
    Assert.areEqual('Writer', team[0].get('name'));
    Assert.areEqual('Check it', team[1].get('name'), 'Deleted agent');
    List<Map<String, Object>> steps = rows(d.get('steps'));
    Assert.areEqual(2, steps.size(), 'Without the start');
    Assert.areEqual('office_writer', steps[0].get('key'));
    Assert.areEqual(1, ((List<Object>) steps[0].get('events')).size());
    Assert.areEqual('approval', steps[1].get('type'));
    Assert.areEqual(0, ((List<Object>) steps[1].get('events')).size());
  }
  @IsTest
  static void keepsTheNewestSteps() {
    AIOfficeService.stepRows = 1;
    List<Map<String, Object>> steps = rows(
      AIOfficeController.watch([SELECT Id FROM AI_Run__c].Id).get('steps')
    );
    Assert.areEqual(1, steps.size());
    Assert.areEqual('approval', steps[0].get('type'));
  }
  @IsTest
  static void refusesOtherUsers() {
    Id run = [SELECT Id FROM AI_Run__c].Id;
    User reader = new User(
      Alias = 'office',
      LastName = 'Reader',
      Email = 'reader@example.invalid',
      Username = 'office.' +
        UserInfo.getOrganizationId() +
        '.' +
        System.now().getTime() +
        '@example.invalid',
      ProfileId = [
        SELECT Id
        FROM Profile
        WHERE Name = 'Minimum Access - Salesforce'
        LIMIT 1
      ]
      .Id,
      TimeZoneSidKey = 'America/New_York',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
    System.runAs(reader) {
      try {
        AIOfficeController.builds();
        Assert.fail();
      } catch (AuraHandledException expected) {
      }
      try {
        AIOfficeController.watch(run);
        Assert.fail();
      } catch (AuraHandledException expected) {
      }
    }
  }
}
