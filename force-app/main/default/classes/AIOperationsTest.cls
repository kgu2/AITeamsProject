@IsTest
private class AIOperationsTest {
  private static final Datetime START = System.now().addMinutes(-30);
  @TestSetup
  static void setup() {
    AIWorkflowTest.grant();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      AI_Workflow__c w = AIWorkflowTest.draft();
      insert w;
      AI_Project__c p = new AI_Project__c(
        Name = 'Usage',
        Monthly_Token_Budget__c = 1000
      );
      insert p;
      AI_Agent__c agent = new AI_Agent__c(
        Name = 'Writer',
        Agent_Key__c = 'usage_writer',
        Agent_Role__c = 'Developer',
        Provider__c = 'OpenAI',
        System_Prompt__c = 'Write.',
        Is_Active__c = true
      );
      insert agent;
      AI_Requirement__c q = new AI_Requirement__c(
        Name = 'Count tokens',
        Description__c = 'Synthetic',
        Priority__c = 'High',
        Project__c = p.Id,
        Workflow__c = w.Id
      );
      insert q;
      AIRunService.writing = true;
      AI_Run__c r = new AI_Run__c(
        Requirement__c = q.Id,
        Workflow__c = w.Id,
        Status__c = 'Completed',
        Started_At__c = START,
        Completed_At__c = START.addSeconds(300),
        Total_Tokens__c = 400,
        Max_Tokens__c = 500
      );
      insert as system r;
      insert as system new List<AI_Step_Run__c>{
        step(r, agent.Id, 'agent', 'Completed', 1, 60, 250, trace(4, 9)),
        step(r, agent.Id, 'agent', 'Failed', 2, 30, 150, 'not json'),
        step(r, null, 'approval', 'Completed', 3, 200, 0, null)
      };
      AIRunService.writing = false;
    }
  }
  private static String trace(Integer rounds, Integer calls) {
    return JSON.serialize(
      new Map<String, Object>{
        'rounds' => rounds,
        'calls' => calls,
        'lastEstimatedInput' => 90000,
        'reservedOutputTokens' => 10000,
        'phase' => 'Completed',
        'events' => new List<String>{
          'Round 1 model · 10 ms · 100 tokens · 1 calls',
          'Round 2 model · 10 ms · 150 tokens · 0 calls · 50 reused input'
        }
      }
    );
  }
  private static AI_Step_Run__c step(
    AI_Run__c r,
    Id agent,
    String type,
    String status,
    Integer sequence,
    Integer seconds,
    Integer tokens,
    String trace
  ) {
    return new AI_Step_Run__c(
      Run__c = r.Id,
      Agent__c = agent,
      Node_Key__c = 'step' + sequence,
      Node_Type__c = type,
      Status__c = status,
      Sequence__c = sequence,
      Attempt_Number__c = 1,
      Error_Code__c = status == 'Failed' ? 'TOKEN_BUDGET' : null,
      Started_At__c = START,
      Completed_At__c = START.addSeconds(seconds),
      Input_Tokens__c = tokens * 4 / 5,
      Output_Tokens__c = tokens / 5,
      Total_Tokens__c = tokens,
      Tool_Trace__c = trace
    );
  }
  private static Map<String, Object> find(
    Object rows,
    String key,
    String value
  ) {
    for (Object raw : (List<Object>) rows)
      if (((Map<String, Object>) raw).get(key) == value)
        return (Map<String, Object>) raw;
    Assert.fail('Missing ' + value);
    return null;
  }
  // The screen gets the answer as JSON, so the tests read the same.
  private static Map<String, Object> overview(Integer days) {
    return (Map<String, Object>) JSON.deserializeUntyped(
      JSON.serialize(AIOperationsController.overview(days, false))
    );
  }
  @IsTest
  static void usageOfAgentsAndBuilds() {
    Map<String, Object> d = overview(7);
    Map<String, Object> agent = find(d.get('agents'), 'name', 'Writer');
    Assert.areEqual(2, agent.get('steps'));
    Assert.areEqual(1, agent.get('failed'));
    Assert.areEqual(400, (Decimal) agent.get('tokens'));
    Assert.areEqual(45, agent.get('seconds'));
    Assert.areEqual(25, agent.get('reusedPercent'), '50 of 200');
    Assert.areEqual(100000, agent.get('request'));
    Assert.areEqual(4, agent.get('requests'));
    Assert.areEqual(9, agent.get('calls'));
    Assert.isNotNull(agent.get('model'), 'The default model is named');
    Map<String, Object> builds = (Map<String, Object>) d.get('builds');
    Assert.areEqual(1, builds.get('completed'));
    Assert.areEqual(400, (Decimal) builds.get('average'));
    Assert.areEqual(100, builds.get('seconds'), 'Without the approval');
    Map<String, Object> problem = find(
      d.get('problems'),
      'code',
      'TOKEN_BUDGET'
    );
    Assert.areEqual(1, problem.get('steps'));
  }
  @IsTest
  static void metricsOfOneBuild() {
    Map<String, Object> runs = (Map<String, Object>) overview(7).get('runs');
    Assert.areEqual(false, runs.get('more'));
    Map<String, Object> run = find(runs.get('rows'), 'name', 'Count tokens');
    Assert.areEqual(400, (Decimal) run.get('tokens'));
    Assert.areEqual(500, (Decimal) run.get('allowed'));
    Assert.areEqual(100, run.get('seconds'));
    Assert.areEqual(200, run.get('waited'));
    Assert.areEqual(2, run.get('agentSteps'));
    Assert.areEqual(1, run.get('failed'));
    Map<String, Object> detail = (Map<String, Object>) JSON.deserializeUntyped(
      JSON.serialize(AIOperationsController.build((Id) run.get('id')))
    );
    Assert.areEqual(3, ((List<Object>) detail.get('steps')).size());
    Map<String, Object> good = find(detail.get('steps'), 'node', 'step1');
    Assert.areEqual('Writer', good.get('agent'));
    Assert.areEqual(60, good.get('seconds'));
    Assert.areEqual(200, (Decimal) good.get('input'));
    Assert.areEqual(25, good.get('reusedPercent'));
    Assert.areEqual(4, good.get('requests'));
    Map<String, Object> bad = find(detail.get('steps'), 'node', 'step2');
    Assert.areEqual('TOKEN_BUDGET', bad.get('code'));
    Assert.isNull(bad.get('requests'), 'Unreadable trace');
    AIOperationsService.stepRows = 1;
    Assert.areEqual(
      true,
      AIOperationsController.build((Id) run.get('id')).get('more')
    );
  }
  @IsTest
  static void orderAndLengthOfTheList() {
    AI_Run__c old = [
      SELECT Requirement__c, Workflow__c
      FROM AI_Run__c
    ];
    AIRunService.writing = true;
    // Still waiting for an approval that nobody decided yet.
    AI_Run__c small = new AI_Run__c(
      Requirement__c = old.Requirement__c,
      Workflow__c = old.Workflow__c,
      Status__c = 'Waiting for Approval',
      Started_At__c = START.addMinutes(10),
      Total_Tokens__c = 5
    );
    insert as system small;
    AI_Step_Run__c waiting = step(
      small,
      null,
      'approval',
      'Waiting for Approval',
      1,
      0,
      0,
      null
    );
    waiting.Started_At__c = START.addMinutes(11);
    waiting.Completed_At__c = null;
    insert as system waiting;
    AIRunService.writing = false;
    AIOperationsService.buildRows = 1;
    for (Boolean largest : new List<Boolean>{ false, true }) {
      Map<String, Object> runs = (Map<String, Object>) AIOperationsController.overview(
          7,
          largest
        )
        .get('runs');
      Assert.areEqual(true, runs.get('more'));
      Map<String, Object> first = (Map<String, Object>) ((List<Object>) runs.get(
        'rows'
      ))[0];
      Assert.areEqual(largest ? old.Id : small.Id, first.get('id'));
      if (!largest) {
        Assert.areEqual(60, first.get('seconds'), 'Stops while it waits');
        Assert.isTrue((Long) first.get('waited') > 60);
      }
    }
  }
  @IsTest
  static void everyDayIsListed() {
    for (Integer days : new List<Integer>{ 7, 30, 90 }) {
      List<Object> rows = (List<Object>) overview(days).get('days');
      Assert.areEqual(days, rows.size());
      Decimal tokens = 0;
      for (Object raw : rows)
        for (
          Object value : ((Map<String, Object>) ((Map<String, Object>) raw)
              .get('agents'))
            .values()
        )
          tokens += (Decimal) value;
      Assert.areEqual(400, tokens);
    }
  }
  @IsTest
  static void limitsAndHealth() {
    Map<String, Object> d = overview(30);
    Map<String, Object> budget = find(d.get('budgets'), 'name', 'Usage');
    Assert.areEqual(1000, budget.get('allowed'));
    // The run can have started in the last month when this test runs at midnight.
    if (START.monthGmt() == System.now().monthGmt()) {
      Assert.areEqual(400, budget.get('used'));
      Assert.areEqual(1, budget.get('buildsLeft'), '600 left, 400 each');
    }
    Assert.isTrue(
      (Integer) find(d.get('limits'), 'key', 'ContentPublicationLimit')
        .get('allowed') > 0
    );
    Map<String, Object> health = (Map<String, Object>) d.get('health');
    Assert.areEqual(0, health.get('stalled'));
    AIRunService.writing = true;
    update as system new AI_Run__c(
      Id = [SELECT Id FROM AI_Run__c]
      .Id,
      Status__c = 'In Progress',
      Last_Activity__c = System.now().addHours(-2)
    );
    AIRunService.writing = false;
    health = (Map<String, Object>) overview(30).get('health');
    Assert.areEqual(1, health.get('stalled'));
    Assert.areEqual(1, health.get('working'));
  }
  @IsTest
  static void refusals() {
    try {
      AIOperationsController.overview(365, false);
      Assert.fail();
    } catch (AuraHandledException expected) {
    }
    User reader = new User(
      Alias = 'opsread',
      LastName = 'Reader',
      Email = 'reader@example.invalid',
      Username = 'operations.' +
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
    Id run = [SELECT Id FROM AI_Run__c].Id;
    System.runAs(reader) {
      try {
        AIOperationsController.overview(7, false);
        Assert.fail();
      } catch (AuraHandledException expected) {
      }
      try {
        AIOperationsController.build(run);
        Assert.fail();
      } catch (AuraHandledException expected) {
      }
    }
  }
}
