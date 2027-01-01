@IsTest
private class AIHardeningTest {
  @TestSetup
  static void setup() {
    AIGitPublicationTest.setupWorkflow(true);
  }
  private static AI_Project__c project() {
    return [SELECT Id FROM AI_Project__c LIMIT 1];
  }
  private static AI_Run__c run() {
    return [SELECT Id, Requirement__c FROM AI_Run__c LIMIT 1];
  }
  private static void budget(Id projectId, Long tokens) {
    update as system new AI_Project__c(
      Id = projectId,
      Build_Workflow_Key__c = 'test',
      Monthly_Token_Budget__c = tokens
    );
  }
  private static Map<String, Object> choice() {
    return (Map<String, Object>) ((List<Object>) AIBuildController.home()
      .get('projects'))[0];
  }
  @IsTest
  static void budgetWarnsAndStops() {
    Id projectId = project().Id;
    Long used = ((Decimal) [
          SELECT SUM(Total_Tokens__c) tokens
          FROM AI_Run__c
        ][0]
        .get('tokens'))
      .longValue();
    Assert.isTrue(used > 0);

    budget(projectId, null);
    Assert.isNull(AIUsageBudget.read(projectId));
    Assert.isNull(AIUsageBudget.read((Id) null));
    Assert.isNull(choice().get('notice'));

    budget(projectId, used * 10);
    Assert.areEqual(10, AIUsageBudget.read(projectId).percent());
    Assert.isNull(choice().get('notice'));

    budget(projectId, (used * 100) / 85);
    Assert.isTrue(((String) choice().get('notice')).contains('%'));
    Assert.isNull(choice().get('problem'));

    AIExecutionContext c = AIExecutionContext.load(
      AIRunService.state(run().Id)
    );
    budget(projectId, used + 5);
    Assert.areEqual(5, AIUsageBudget.available(c));
    Assert.isTrue(AIUsageBudget.limits(c, 5));

    budget(projectId, used);
    Assert.areEqual(AIUsageBudget.SPENT, choice().get('problem'));
    Assert.isNull(choice().get('notice'));
    try {
      AIBuildController.start(projectId, 'Change it', null);
      Assert.fail('Expected a refusal');
    } catch (AuraHandledException e) {
      Assert.areEqual(AIUsageBudget.SPENT, e.getMessage());
    }
    // The other launch path has the same limit.
    Map<String, Object> draft = AIRequirementService.saveDraft(
      new AI_Requirement__c(
        Name = 'Second',
        Description__c = 'Docs',
        Project__c = projectId,
        Workflow__c = [SELECT Workflow__c FROM AI_Run__c LIMIT 1]
        .Workflow__c
      ),
      null
    );
    try {
      AIRequirementService.launch(
        ((AI_Requirement__c) draft.get('record')).Id,
        (String) draft.get('revision'),
        null
      );
      Assert.fail('Expected a refusal');
    } catch (AIRequirementService.InvalidRequestException e) {
      Assert.areEqual(AIUsageBudget.SPENT, e.getMessage());
    }
  }
  private static Integer files(Id runId) {
    return [
      SELECT COUNT()
      FROM ContentVersion
      WHERE FirstPublishLocationId = :runId
    ];
  }
  @IsTest
  static void cleanupKeepsApprovalEvidence() {
    Id runId = run().Id;
    Integer evidence = files(runId);
    Assert.isTrue(evidence > 0);
    Assert.isTrue(AIFileCleanup.candidates(runId).isEmpty());
    AIExecutionContext.saveVersion(
      runId,
      'old state',
      AIExecutionContext.STATE_TITLE,
      'run-state.txt'
    );
    Assert.areEqual(1, AIFileCleanup.candidates(runId).size());
    AIFileCleanup job = new AIFileCleanup();
    job.execute(null, new List<SObject>{ new AI_Run__c(Id = runId) });
    Assert.areEqual(evidence, files(runId));

    // Cancelling keeps the evidence of a run that reached a final approval.
    AIRunService.requestCancellation(runId);
    Assert.areEqual('Cancelled', AIRunService.state(runId).Status__c);
    Assert.isTrue(AIFileCleanup.candidates(runId).isEmpty());
  }
  @IsTest
  static void readingAndPublishingCredentials() {
    Assert.areEqual('AgentOps_GitHub', AIGitHubClient.credential('GET'));
    User publisher = new User(
      ProfileId = UserInfo.getProfileId(),
      Username = UserInfo.getOrganizationId() + '.split@example.com',
      Alias = 'split',
      LastName = 'Split',
      Email = 'split@example.com',
      TimeZoneSidKey = 'America/New_York',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
    insert publisher;
    System.runAs(publisher) {
      Assert.areEqual('AgentOps_GitHub', AIGitHubClient.credential('POST'));
    }
    insert new PermissionSetAssignment(
      AssigneeId = publisher.Id,
      PermissionSetId = [
        SELECT Id
        FROM PermissionSet
        WHERE Name = 'AgentOps_Publisher'
      ]
      .Id
    );
    System.runAs(publisher) {
      Assert.areEqual(
        'AgentOps_GitHub_Publish',
        AIGitHubClient.credential('POST')
      );
      Assert.areEqual('AgentOps_GitHub', AIGitHubClient.credential('GET'));
    }
  }
  @IsTest
  static void cleanupSelectsOnlyOldFinishedRuns() {
    Test.startTest();
    Id job = Database.executeBatch(new AIFileCleanup(), 1);
    Test.stopTest();
    Assert.areEqual(
      0,
      [SELECT TotalJobItems FROM AsyncApexJob WHERE Id = :job].TotalJobItems
    );
    try {
      Assert.isNull(new AIFileCleanup(7));
      Assert.fail('Expected a refusal');
    } catch (AIExecutionContext.ExecutionException e) {
      Assert.isTrue(e.getMessage().contains('30'));
    }
  }
  // Saved state is full of hashes, and some of them contain 068 or 069.
  @IsTest
  static void cleanupReadsHashesInTheState() {
    Set<String> found = new Set<String>();
    AIFileCleanup.collect(
      found,
      '{"hash":"069086bcfae42f146a' +
        'f'.repeat(46) +
        '","file":"068aj00000T1CWHAA3"}'
    );
    Assert.isTrue(found.contains('068aj00000T1CWH'));
  }
  @IsTest
  static void cleanupOfAStoppedRunWithoutApproval() {
    AI_Run__c first = run();
    AI_Requirement__c q = [
      SELECT Project__c, Workflow__c
      FROM AI_Requirement__c
      WHERE Id = :first.Requirement__c
    ];
    AI_Requirement__c other = new AI_Requirement__c(
      Name = 'Stopped',
      Description__c = 'Docs',
      Project__c = q.Project__c,
      Workflow__c = q.Workflow__c
    );
    insert other;
    Id runId = AIRunService.initialize(other.Id);
    AIExecutionContext.saveVersion(runId, 'draft output');
    Assert.isTrue(AIFileCleanup.candidates(runId).isEmpty());
    AIWorkflowDispatcher.simulate = true;
    AICancellationService.cancel(runId);
    Assert.areEqual('Cancelled', AIRunService.state(runId).Status__c);
    Assert.areEqual(1, AIFileCleanup.candidates(runId).size());
  }
}
