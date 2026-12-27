@IsTest
private class AIRequirementTest {
  @TestSetup
  static void setup() {
    AIWorkflowTest.grant();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      AI_Workflow__c w = AIWorkflowTest.draft();
      w.Definition_JSON__c = '{"schemaVersion":1,"startNode":"begin","nodes":[{"id":"begin","type":"start","transitions":{"success":"finish"}},{"id":"finish","type":"end","outcome":"Completed"}]}';
      insert w;
      Assert.isTrue(AIWorkflowService.publish(w.Id).isValid);
    }
  }
  private static AI_Requirement__c draft() {
    return new AI_Requirement__c(
      Name = 'Library',
      Description__c = 'Renew books',
      Priority__c = 'High'
    );
  }
  private static String rev(Id q) {
    return (String) AIRequirementController.detail(q).get('revision');
  }
  private static void reject(Id q, String version, Id prior) {
    try {
      AIRequirementController.launch(q, version, prior);
      Assert.fail();
    } catch (AuraHandledException expected) {
    }
  }
  @IsTest
  static void lifecycle() {
    AI_Requirement__c q = draft();
    q = (AI_Requirement__c) AIRequirementController.saveDraft(q, null)
      .get('record');
    String oldVersion = rev(q.Id);
    Assert.areEqual(
      1,
      AIRequirementController.search('Lib', 'Draft', 'High').size()
    );
    Id w = AIRequirementController.catalog()[0].Id;
    Assert.isNotNull(AIRequirementController.preview(w).get('lines'));
    q.Workflow__c = w;
    q.Description__c = 'Renew once';
    AIRequirementController.saveDraft(q, oldVersion);
    try {
      AIRequirementController.saveDraft(q, oldVersion);
      Assert.fail();
    } catch (AuraHandledException expected) {
    }
    reject(q.Id, oldVersion, null);
    String version = rev(q.Id);
    AIWorkflowDispatcher.simulate = true;
    Id run = AIRequirementController.launch(q.Id, version, null).get('runId');
    Assert.isNotNull(AIRunService.state(run).Active_Execution_Key__c);
    Assert.areEqual(
      'Renew once',
      AIExecutionContext.load(AIRunService.state(run))
        .requirement.Description__c
    );
    reject(q.Id, version, null);
    Assert.isFalse(
      Database.update(
          new AI_Requirement__c(Id = q.Id, Name = 'Modified'),
          false
        )
        .isSuccess()
    );
    AICancellationService.cancel(run);
    Assert.areEqual(
      'Cancelled',
      [SELECT Status__c FROM AI_Requirement__c].Status__c
    );
    version = rev(q.Id);
    Id nextRun = AIRequirementController.launch(q.Id, version, run)
      .get('runId');
    AICancellationService.cancel(run);
    Assert.areEqual(
      'In Progress',
      [SELECT Status__c FROM AI_Requirement__c].Status__c
    );
    Assert.areEqual(2, AIRequirementController.history(q.Id).size());
    AICancellationService.cancel(nextRun);
    reject(q.Id, rev(q.Id), run);
  }
  @IsTest
  static void denied() {
    AI_Requirement__c q = draft();
    q.Workflow__c = AIRequirementController.catalog()[0].Id;
    insert q;
    String revision = rev(q.Id);
    User reader = new User(
      Alias = 'rqreader',
      LastName = 'Reader',
      Email = 'reader@example.invalid',
      Username = 'rq.' +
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
      reject(q.Id, revision, null);
      try {
        AIRequirementController.saveDraft(q, revision);
        Assert.fail('Denied user edited a draft');
      } catch (AuraHandledException expected) {
      }
    }
    Assert.areEqual(0, [SELECT COUNT() FROM AI_Run__c]);
  }
  @IsTest
  static void dispatchJob() {
    AI_Requirement__c q = draft();
    q.Workflow__c = AIRequirementController.catalog()[0].Id;
    insert q;
    Integer beforeJobs = Limits.getQueueableJobs();
    Id run = AIRequirementController.launch(q.Id, rev(q.Id), null).get('runId');
    Assert.areEqual(beforeJobs + 1, Limits.getQueueableJobs());
    Assert.isTrue(
      AIRunService.state(run).Active_Execution_Key__c.startsWith('dispatch:')
    );
    Assert.areEqual(
      UserInfo.getUserId(),
      [SELECT Submitted_By__c FROM AI_Requirement__c].Submitted_By__c
    );
    AICancellationService.cancel(run);
  }
  @IsTest
  static void validation() {
    AI_Requirement__c q = draft();
    q.Description__c = ' ';
    try {
      AIRequirementController.saveDraft(q, null);
      Assert.fail();
    } catch (AuraHandledException expected) {
    }
    q = draft();
    insert q;
    Assert.isFalse(
      Database.update(
          new AI_Requirement__c(Id = q.Id, Status__c = 'Completed'),
          false
        )
        .isSuccess()
    );
    reject(q.Id, rev(q.Id), null);
  }
  @IsTest
  static void rollback() {
    AI_Requirement__c q = draft();
    Id w = AIRequirementController.catalog()[0].Id;
    q.Workflow__c = AIWorkflowService.cloneDraft(w);
    insert q;
    reject(q.Id, rev(q.Id), null);
    Id newer = q.Workflow__c;
    q.Workflow__c = w;
    update q;
    AIWorkflowDispatcher.failEnqueue = true;
    reject(q.Id, rev(q.Id), null);
    AIWorkflowDispatcher.failEnqueue = false;
    Assert.isTrue(AIWorkflowService.publish(newer).isValid);
    reject(q.Id, rev(q.Id), null);
    Assert.areEqual(0, [SELECT COUNT() FROM AI_Run__c]);
    Assert.areEqual(
      'Draft',
      [SELECT Status__c FROM AI_Requirement__c].Status__c
    );
    Assert.isNull(
      [SELECT Submitted_By__c FROM AI_Requirement__c].Submitted_By__c
    );
  }
}
