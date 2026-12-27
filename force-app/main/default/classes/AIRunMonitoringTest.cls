@IsTest
private class AIRunMonitoringTest {
  @TestSetup
  static void setup() {
    AIWorkflowTest.grant();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      AI_Workflow__c w = AIWorkflowTest.draft();
      w.Definition_JSON__c = '{"schemaVersion":1,"startNode":"begin","nodes":[{"id":"begin","type":"start","transitions":{"success":"check"}},{"id":"check","label":"Frozen branch","type":"decision","config":{"path":"requirement.priority","operator":"equals","value":"High"},"transitions":{"match":"yes","otherwise":"no"}},{"id":"yes","type":"end","outcome":"Completed"},{"id":"no","type":"end","outcome":"Failed"}]}';
      insert w;
      Assert.isTrue(AIWorkflowService.publish(w.Id).isValid);
      for (String title : new List<String>{ 'Alpha', 'Beta' }) {
        AI_Requirement__c q = new AI_Requirement__c(
          Name = title,
          Priority__c = 'High',
          Description__c = 'Synthetic',
          Workflow__c = w.Id
        );
        insert q;
        Id run = AIRunService.initialize(q.Id);
        if (title == 'Alpha') {
          for (Integer i = 0; i < 3; i++)
            AIOrchestrationEngine.processOne(run);
        }
      }
      insert new AI_Run__c();
    }
  }
  private static Id active() {
    return [SELECT Id FROM AI_Run__c WHERE Status__c = 'In Progress'].Id;
  }
  @IsTest
  static void metrics() {
    Id id = active();
    Map<String, Object> d = AIRunMonitoringService.dashboard();
    Assert.areEqual(2, d.get('total'));
    Assert.areEqual(100, d.get('rate'));
    Assert.areEqual(1, d.get('samples'));
    Assert.areEqual(1, ((Map<String, Integer>) d.get('counts')).get('Queued'));
    AIRunController.cancel(id);
    AIRunController.cancel(id);
    Assert.areEqual(50, AIRunController.dashboard().get('rate'));
    Assert.areEqual('Cancelled', AIRunService.state(id).Status__c);
  }
  @IsTest
  static void listing() {
    Id workflow = AIRunController.workflows()[0].Id;
    AIRunMonitoringService.pageSize = 1;
    Map<String, Object> first = AIRunMonitoringService.page(
      null,
      null,
      null,
      null,
      null,
      false,
      null,
      null
    );
    Assert.areEqual(true, first.get('more'));
    AI_Run__c r = ((List<AI_Run__c>) first.get('rows'))[0];
    Map<String, Object> second = AIRunController.page(
      null,
      null,
      null,
      null,
      null,
      false,
      r.CreatedDate,
      r.Id
    );
    Assert.areEqual(false, second.get('more'));
    Assert.areNotEqual(r.Id, ((List<AI_Run__c>) second.get('rows'))[0].Id);
    List<AI_Run__c> hits = (List<AI_Run__c>) AIRunController.page(
        'Alpha',
        'Completed',
        workflow,
        Date.today(),
        Date.today(),
        true,
        null,
        null
      )
      .get('rows');
    Assert.areEqual(1, hits.size());
    AIWorkflowService.archive(workflow);
    Map<String, Object> d = AIRunController.detail(hits[0].Id, true);
    Assert.isTrue(JSON.serialize(d.get('plan')).contains('Frozen branch'));
    List<AI_Step_Run__c> steps = (List<AI_Step_Run__c>) d.get('attempts');
    Assert.areEqual(3, steps.size());
    AIRunMonitoringService.attemptLimit = 1;
    Map<String, Object> older = AIRunController.older(hits[0].Id, steps[0].Id);
    Assert.areEqual(true, older.get('truncated'));
    Assert.areEqual(
      steps[1].Id,
      ((List<AI_Step_Run__c>) older.get('attempts'))[0].Id
    );
    Assert.areEqual(
      false,
      AIRunController.older(hits[0].Id, steps[1].Id).get('truncated')
    );
    Assert.areEqual('yes', steps[0].Node_Key__c);
    Assert.isNotNull(
      AIRunController.inspect(hits[0].Id, steps[0].Id).get('output')
    );
    try {
      AIRunController.inspect(active(), steps[0].Id);
      Assert.fail();
    } catch (AuraHandledException expected) {
    }
  }
  @IsTest
  static void files() {
    Assert.areEqual(
      'Review authorization rules',
      AIRunMonitoringService.safe('Review authorization rules')
    );
    Assert.areEqual(
      'Sensitive content withheld',
      AIRunMonitoringService.safe('Authorization: Basic example')
    );
    String heading = '**FR7 - CRUD authorization:** Enforce object permissions.';
    Assert.areEqual(heading, AIRunMonitoringService.safe(heading));
    for (
      String header : new List<String>{
        '**Authorization:** Basic example',
        'Authorization: custom-value',
        '{"Authorization":"example"}',
        'Cookie: example',
        'session_id=example'
      }
    ) {
      Assert.areEqual(
        'Sensitive content withheld',
        AIRunMonitoringService.safe(header)
      );
    }
    Id version = AIExecutionContext.saveVersion(active(), 'artifact');
    Map<String, Object> dto = new Map<String, Object>();
    AIRunMonitoringService.artifact(dto, 'output', version);
    Assert.isNotNull(dto.get('outputFile'));
    Assert.isFalse(JSON.serialize(dto).contains('VersionData'));
  }
  @IsTest
  static void denied() {
    Id run = active();
    Id step = [SELECT Id FROM AI_Step_Run__c LIMIT 1].Id;
    User reader = new User(
      Alias = 'monitor',
      LastName = 'Reader',
      Email = 'reader@example.invalid',
      Username = 'monitor.' +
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
        AIRunController.detail(run, true);
        Assert.fail();
      } catch (AuraHandledException expected) {
      }
      try {
        AIRunController.inspect(run, step);
        Assert.fail();
      } catch (AuraHandledException expected) {
      }
      try {
        AIRunController.cancel(run);
        Assert.fail();
      } catch (AuraHandledException expected) {
      }
    }
    Assert.areEqual('In Progress', AIRunService.state(run).Status__c);
  }
}
