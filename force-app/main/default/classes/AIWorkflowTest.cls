@IsTest
public class AIWorkflowTest {
  @TestSetup
  static void setup() {
    List<AI_Agent__c> agents = new List<AI_Agent__c>();
    for (
      String key : new List<String>{
        'business_analyst',
        'solution_architect',
        'inactive'
      }
    ) {
      agents.add(
        new AI_Agent__c(
          Name = key,
          Agent_Key__c = key,
          Is_Active__c = key != 'inactive',
          Provider__c = 'OpenAI',
          System_Prompt__c = 'Test'
        )
      );
    }
    insert agents;
  }
  // Assigning a permission set locks the user record, so test classes running at
  // the same time wait for each other. Skip it when the user has the permission.
  public static void grant() {
    CustomPermission cp = [
      SELECT Id
      FROM CustomPermission
      WHERE DeveloperName = 'Manage_AI_Workflows'
      LIMIT 1
    ];
    if (
      [
        SELECT COUNT()
        FROM PermissionSetAssignment
        WHERE
          AssigneeId = :UserInfo.getUserId()
          AND PermissionSetId IN (
            SELECT ParentId
            FROM SetupEntityAccess
            WHERE SetupEntityId = :cp.Id
          )
      ] > 0
    )
      return;
    PermissionSet ps = new PermissionSet(
      Name = 'WorkflowTestManager',
      Label = 'Workflow Test Manager'
    );
    insert as system ps;
    insert as system new SetupEntityAccess(
      ParentId = ps.Id,
      SetupEntityId = cp.Id
    );
    insert as system new PermissionSetAssignment(
      AssigneeId = UserInfo.getUserId(),
      PermissionSetId = ps.Id
    );
  }
  public static AI_Workflow__c draft() {
    StaticResource sample = [
      SELECT Body
      FROM StaticResource
      WHERE Name = 'AIWorkflowSample'
      LIMIT 1
    ];
    return new AI_Workflow__c(
      Name = 'Test',
      Workflow_Key__c = 'TEST',
      Developer_Key__c = 'TEST_V1',
      Version__c = 1,
      Status__c = 'Draft',
      Is_Active__c = false,
      Max_Steps__c = 20,
      Max_Retries__c = 2,
      Definition_JSON__c = sample.Body.toString()
    );
  }
  private static void invalid(AI_Workflow__c w, String expected) {
    AIWorkflowValidator.Result r = AIWorkflowValidator.validate(w);
    Assert.isFalse(r.isValid, expected);
    Assert.isTrue(
      JSON.serialize(r.errors).containsIgnoreCase(expected),
      JSON.serialize(r.errors)
    );
  }
  @IsTest
  static void syntax() {
    AI_Workflow__c w = draft();
    w.Definition_JSON__c = '{';
    invalid(w, 'Malformed');
    w.Definition_JSON__c = '{"schemaVersion":2}';
    invalid(w, 'schemaVersion');
    w.Definition_JSON__c = '{"schemaVersion":1,"nodes":[]}';
    invalid(w, 'Exactly one');
    w.Definition_JSON__c = '{"schemaVersion":1,"nodes":[{"id":"x","type":"unknown"}]}';
    invalid(w, 'Unknown');
    w.Definition_JSON__c = '{"schemaVersion":1,"nodes":[{"id":"","type":"start"}]}';
    invalid(w, 'nonblank');
    w.Definition_JSON__c = '{"schemaVersion":1,"nodes":[{"id":"x","type":"start","next":"y"}]}';
    invalid(w, 'named transitions');
  }
  @IsTest
  static void graph() {
    AI_Workflow__c w = draft();
    AIWorkflowDefinition d = AIWorkflowParser.parse(w.Definition_JSON__c);
    Assert.areEqual('business_analyst', d.getNode('ba').agentKey);
    Assert.isNull(d.getNode('missing'));
    d.startNode = 'ba';
    w.Definition_JSON__c = JSON.serialize(d);
    invalid(w, 'startNode');
    d.startNode = 'start';
    d.getNode('ba').transitions.put('success', 'none');
    w.Definition_JSON__c = JSON.serialize(d);
    invalid(w, 'Invalid transition');
    invalid(w, 'Unreachable');
    d.getNode('ba').transitions.put('success', 'ba');
    d.getNode('ba').transitions.put('failure', 'ba');
    w.Definition_JSON__c = JSON.serialize(d);
    invalid(w, 'No path');
    invalid(w, 'Cycles');
    d.getNode('ba').transitions.remove('failure');
    d.getNode('failed').transitions.put('success', 'ba');
    d.getNode('completed').outcome = 'Bad';
    w.Definition_JSON__c = JSON.serialize(d);
    invalid(w, 'Expected exactly');
    invalid(w, 'End nodes');
    invalid(w, 'End outcome');
    d.nodes.add(d.nodes[0]);
    w.Definition_JSON__c = JSON.serialize(d);
    invalid(w, 'Duplicate');
  }
  @IsTest
  static void rejectUnexecutableDraft() {
    AI_Workflow__c w = draft();
    w.Max_Retries__c = 999;
    invalid(w, 'Max retries');
    w.Max_Retries__c = 998;
    Assert.isTrue(AIWorkflowValidator.validate(w).isValid);
    AI_Agent__c a = [
      SELECT Id
      FROM AI_Agent__c
      WHERE Agent_Key__c = 'business_analyst'
    ];
    a.Tool_Configuration__c = '{}';
    Assert.isFalse(Database.update(a, false).isSuccess());
    a.Tool_Configuration__c = '["github_get_repository"]';
    update a;
    Assert.isTrue(AIWorkflowValidator.validate(w).isValid);
  }
  @IsTest
  static void agentsAndLimits() {
    AI_Workflow__c w = draft();
    Integer before = Limits.getQueries();
    Assert.isTrue(AIWorkflowValidator.validate(w).isValid);
    Assert.areEqual(before + 1, Limits.getQueries());
    w.Max_Steps__c = 3;
    invalid(w, 'Path exceeds');
    w.Max_Steps__c = 0;
    w.Max_Retries__c = -1;
    invalid(w, 'Max steps');
    invalid(w, 'Max retries');
    AIWorkflowDefinition d = AIWorkflowParser.parse(w.Definition_JSON__c);
    d.getNode('ba').agentKey = 'inactive';
    d.getNode('architect').agentKey = 'missing';
    w.Definition_JSON__c = JSON.serialize(d);
    Integer count = 0;
    for (
      AIWorkflowValidator.Issue issue : AIWorkflowValidator.validate(w).errors
    )
      if (issue.message.startsWith('Agent missing'))
        count++;
    Assert.areEqual(2, count);
    for (String kind : new List<String>{ 'external_job', 'action' }) {
      d.getNode('ba').type = kind;
      w.Definition_JSON__c = JSON.serialize(d);
      invalid(w, 'cannot be published');
    }
  }
  @IsTest
  static void lifecycle() {
    grant();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      AI_Workflow__c w = draft();
      insert w;
      Assert.isTrue(AIWorkflowController.validateWorkflow(w.Id).isValid);
      Assert.isTrue(AIWorkflowController.publishWorkflow(w.Id).isValid);
      Assert.areEqual(
        'Published',
        AIWorkflowController.getWorkflow(w.Id).Status__c
      );
      Assert.areEqual('start', AIWorkflowService.getDefinition(w.Id).startNode);
      AI_Run__c history = new AI_Run__c(
        Workflow__c = w.Id,
        Workflow_Snapshot__c = w.Definition_JSON__c
      );
      insert as system history;
      String storedSnapshot = [
        SELECT Workflow_Snapshot__c
        FROM AI_Run__c
        WHERE Id = :history.Id
        WITH SYSTEM_MODE
      ]
      .Workflow_Snapshot__c;
      Assert.isNotNull(storedSnapshot);
      Id second = AIWorkflowController.createDraftVersion(w.Id);
      AI_Workflow__c v = AIWorkflowService.details(second);
      Assert.areEqual('TEST_V2', v.Developer_Key__c);
      Assert.areEqual('Draft', v.Status__c);
      Assert.isFalse(v.Is_Active__c);
      Assert.isNull(v.Published_Date__c);
      Assert.areEqual(w.Id, AIWorkflowService.latestActive('TEST').Id);
      Assert.isTrue(AIWorkflowService.publish(second).isValid);
      Assert.isFalse(AIWorkflowService.details(w.Id).Is_Active__c);
      Assert.areEqual(second, AIWorkflowService.latestActive('TEST').Id);
      AIWorkflowService.archive(w.Id);
      AIWorkflowService.archive(second);
      Assert.isNull(AIWorkflowService.latestActive('TEST'));
      Assert.areEqual('Archived', AIWorkflowService.details(second).Status__c);
      AI_Run__c saved = [
        SELECT Workflow__c, Workflow_Snapshot__c
        FROM AI_Run__c
        WHERE Id = :history.Id
        WITH SYSTEM_MODE
      ];
      Assert.areEqual(w.Id, saved.Workflow__c);
      Assert.areEqual(storedSnapshot, saved.Workflow_Snapshot__c);
    }
  }
  @IsTest
  static void protections() {
    grant();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      AI_Workflow__c w = draft();
      insert w;
      Assert.isFalse(Database.insert(draft(), false).isSuccess());
      Assert.isTrue(AIWorkflowService.publish(w.Id).isValid);
      for (
        AI_Workflow__c patch : new List<AI_Workflow__c>{
          new AI_Workflow__c(Id = w.Id, Definition_JSON__c = '{}'),
          new AI_Workflow__c(Id = w.Id, Max_Steps__c = 42),
          new AI_Workflow__c(
            Id = w.Id,
            Version__c = 2,
            Developer_Key__c = 'TEST_V2'
          ),
          new AI_Workflow__c(Id = w.Id, Status__c = 'Draft'),
          new AI_Workflow__c(Id = w.Id, Is_Active__c = false)
        }
      )
        Assert.isFalse(Database.update(patch, false).isSuccess());
      Assert.isFalse(Database.delete(w, false).isSuccess());
      Id nextId = AIWorkflowService.cloneDraft(w.Id);
      update new AI_Workflow__c(Id = nextId, Definition_JSON__c = '{}');
      Assert.isFalse(AIWorkflowService.publish(nextId).isValid);
      Assert.areEqual(w.Id, AIWorkflowService.latestActive('TEST').Id);
    }
  }
  @IsTest
  static void unauthorized() {
    User ordinary = new User(
      ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1]
      .Id,
      Username = 'ordinary.' +
        UserInfo.getOrganizationId() +
        '.' +
        DateTime.now().getTime() +
        '@example.invalid',
      LastName = 'Ordinary',
      Alias = 'ordinary',
      Email = 'ordinary@example.invalid',
      TimeZoneSidKey = 'America/New_York',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
    insert as system ordinary;
    insert as system new PermissionSetAssignment(
      AssigneeId = ordinary.Id,
      PermissionSetId = [
        SELECT Id
        FROM PermissionSet
        WHERE Name = 'AgentOps_Access'
      ]
      .Id
    );
    System.runAs(ordinary) {
      Assert.isFalse(FeatureManagement.checkPermission('Manage_AI_Workflows'));
      Assert.areEqual(false, AIWorkflowController.workspace().get('manager'));
      AI_Workflow__c w = draft();
      insert w;
      try {
        AIWorkflowController.archiveWorkflow(w.Id);
        Assert.fail();
      } catch (AuraHandledException expected) {
        Assert.isNotNull(expected.getMessage());
      }
      try {
        AIWorkflowController.publishReviewed(
          w.Id,
          (String) AIWorkflowController.editor(w.Id).get('revision')
        );
        Assert.fail();
      } catch (AuraHandledException expected) {
        Assert.isNotNull(expected.getMessage());
      }
      Assert.isFalse(
        Database.update(
            new AI_Workflow__c(
              Id = w.Id,
              Status__c = 'Published',
              Is_Active__c = true
            ),
            false
          )
          .isSuccess()
      );
      try {
        AIWorkflowController.publishWorkflow(w.Id);
        Assert.fail();
      } catch (AuraHandledException e) {
        Assert.isNotNull(e.getMessage());
      }
      try {
        AIWorkflowController.createDraftVersion(w.Id);
        Assert.fail();
      } catch (AuraHandledException e) {
        Assert.isNotNull(e.getMessage());
      }
      try {
        AIWorkflowService.archive(w.Id);
        Assert.fail();
      } catch (AIWorkflowService.WorkflowException e) {
        Assert.isNotNull(e.getMessage());
      }
      Assert.areEqual('Draft', AIWorkflowService.details(w.Id).Status__c);
    }
  }
}
