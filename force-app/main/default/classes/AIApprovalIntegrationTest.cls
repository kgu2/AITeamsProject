@IsTest
private class AIApprovalIntegrationTest {
  private class MockAgent implements HttpCalloutMock {
    public HttpResponse respond(HttpRequest request) {
      HttpResponse response = new HttpResponse();
      response.setStatusCode(200);
      response.setBody(
        '{"id":"mock","model":"resolved","status":"completed","usage":{"input_tokens":10,"output_tokens":5,"total_tokens":15},"output":[{"type":"message","content":[{"type":"output_text","text":"' +
          'x'.repeat(33000) +
          '"}]}]}'
      );
      return response;
    }
  }
  @future(callout=true)
  private static void reviewArtifact(Id runId) {
    AIWorkflowDispatcher.simulate = true;
    Test.setMock(HttpCalloutMock.class, new MockAgent());
    AI_Step_Run__c agent = AIWorkflowDispatcher.attempt(
      AIRunService.state(runId).Active_Execution_Key__c
    );
    Assert.areEqual(
      'In Progress',
      AIRunService.executeClaim(
        runId,
        agent.Execution_Key__c,
        agent.Execution_Token__c,
        runId
      )
    );
    Assert.areEqual('Waiting for Approval', executeNext(runId));
    AI_Approval__c gate = [
      SELECT Id, Step_Run__c
      FROM AI_Approval__c
      WHERE Run__c = :runId
    ];
    String context = AIApprovalService.getApproval(gate.Id).Context_JSON__c;
    Assert.isTrue(context.contains('ba'));
    Assert.isFalse(context.contains('xxxxxxxx'));
    Id versionId = AIExecutionContext.load(AIRunService.state(runId))
      .outputs.get('ba')
      .versionId;
    Id doc = [
      SELECT ContentDocumentId
      FROM ContentVersion
      WHERE Id = :versionId
      LIMIT 1
    ]
    .ContentDocumentId;
    Assert.isTrue(context.contains(String.valueOf(doc)));
    AIApprovalReview review = AIApprovalController.review(gate.Step_Run__c);
    Assert.areEqual(1, review.sources.size());
    insert as user new ContentVersion(
      ContentDocumentId = doc,
      Title = 'Replacement',
      PathOnClient = 'new.txt',
      VersionData = Blob.valueOf('Newer body')
    );
    AIApprovalOutput output = AIApprovalController.deliverable(
      gate.Step_Run__c,
      gate.Id,
      review.sources[0].Id
    );
    Assert.areEqual(versionId, output.versionId);
    System.runAs(reviewer()) {
      try {
        AIApprovalController.deliverable(
          gate.Step_Run__c,
          gate.Id,
          review.sources[0].Id
        );
        Assert.fail('An inaccessible review must not return the version');
      } catch (AuraHandledException e) {
        Assert.isNotNull(e.getMessage());
      }
    }
    Assert.areEqual(33000, output.body.length());
    try {
      AIApprovalController.deliverable(
        gate.Step_Run__c,
        gate.Id,
        gate.Step_Run__c
      );
      Assert.fail('Only upstream agents are eligible');
    } catch (AuraHandledException e) {
      Assert.isNotNull(e.getMessage());
    }
    AIApprovalService.approve(gate.Id, null);
    AI_Run__c resumed = AIRunService.state(runId);
    Assert.areEqual('architect', resumed.Current_Node_Key__c);
    Assert.areEqual(15, resumed.Total_Tokens__c);
    Assert.areEqual(
      33000,
      AIExecutionContext.load(resumed).getOutput('ba').length()
    );
    Assert.areEqual(1, Limits.getCallouts());
  }
  @IsTest
  static void upstreamFile() {
    for (
      String key : new List<String>{ 'business_analyst', 'solution_architect' }
    )
      insert new AI_Agent__c(
        Name = key,
        Agent_Key__c = key,
        Provider__c = 'OpenAI',
        Is_Active__c = true,
        System_Prompt__c = key,
        User_Prompt_Template__c = 'Read {{requirement}}'
      );
    AI_Workflow__c w = AIWorkflowTest.draft();
    w.Workflow_Key__c = 'FILE43';
    w.Developer_Key__c = 'FILE43_V1';
    AIWorkflowDefinition d = AIWorkflowParser.parse(w.Definition_JSON__c);
    d.getNode('ba').transitions.put('success', 'first');
    AIWorkflowDefinition.Node gate = AIWorkflowParser.parse(
        graph(reviewer().Id)
      )
      .getNode('first');
    gate.transitions.put('approved', 'architect');
    d.nodes.add(gate);
    w.Definition_JSON__c = JSON.serialize(d);
    insert w;
    Assert.isTrue(AIWorkflowService.publish(w.Id).isValid);
    AI_Requirement__c q = new AI_Requirement__c(
      Name = 'File test',
      Workflow__c = w.Id,
      Description__c = 'Synthetic'
    );
    insert q;
    Id runId = AIRunService.initialize(q.Id);
    AIWorkflowDispatcher.simulate = true;
    AIWorkflowDispatcher.start(runId);
    executeNext(runId);
    AIWorkflowDispatcher.claim(runId, runId);
    Test.startTest();
    reviewArtifact(runId);
    Test.stopTest();
    Assert.areEqual('architect', AIRunService.state(runId).Current_Node_Key__c);
  }
  private static User reviewer() {
    return [
      SELECT Id
      FROM User
      WHERE Alias = 'rev43' AND LastName = 'ReviewGate43'
      LIMIT 1
    ];
  }
  private static String graph(Id reviewerId) {
    return '{"schemaVersion":1,"startNode":"start","nodes":[' +
      '{"id":"start","type":"start","transitions":{"success":"first"}},' +
      '{"id":"first","type":"approval","label":"First","config":{"instructions":"Check","assignment":"runInitiator"},"transitions":{"approved":"second"}},' +
      '{"id":"second","type":"approval","label":"Second","config":{"instructions":"Verify","assignment":"specificUser","userId":"' +
      reviewerId +
      '"},"transitions":{"approved":"end"}},' +
      '{"id":"end","type":"end","outcome":"Completed"}]}';
  }
  private static String executeNext(Id runId) {
    AIWorkflowDispatcher.claim(runId, runId);
    AI_Step_Run__c step = AIWorkflowDispatcher.attempt(
      AIRunService.state(runId).Active_Execution_Key__c
    );
    return AIRunService.executeClaim(
      runId,
      step.Execution_Key__c,
      step.Execution_Token__c,
      runId
    );
  }
  @TestSetup
  static void setup() {
    AIWorkflowTest.grant();
    User other = new User(
      Alias = 'rev43',
      LastName = 'ReviewGate43',
      Email = 'review43@example.invalid',
      Username = 'review43' +
        UserInfo.getOrganizationId() +
        System.now().getTime() +
        '@example.invalid',
      ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1]
      .Id,
      TimeZoneSidKey = 'America/New_York',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
    insert as system other;
    insert as system new PermissionSetAssignment(
      AssigneeId = other.Id,
      PermissionSetId = [
        SELECT Id
        FROM PermissionSet
        WHERE Name = 'AgentOps_Access'
      ]
      .Id
    );
    System.runAs(new User(Id = UserInfo.getUserId())) {
      AI_Workflow__c w = AIWorkflowTest.draft();
      w.Definition_JSON__c = graph(other.Id);
      insert w;
      AIWorkflowValidator.Result published = AIWorkflowService.publish(w.Id);
      Assert.isTrue(published.isValid, JSON.serialize(published.errors));
      AI_Requirement__c q = new AI_Requirement__c(
        Name = 'Gate',
        Workflow__c = w.Id,
        Description__c = 'Test'
      );
      insert q;
      Id runId = AIRunService.initialize(q.Id);
      AIWorkflowDispatcher.simulate = true;
      AIWorkflowDispatcher.start(runId);
      Assert.areEqual('In Progress', executeNext(runId));
      Assert.areEqual('Waiting for Approval', executeNext(runId));
    }
  }
  private static AI_Approval__c first() {
    AIWorkflowDispatcher.simulate = true;
    return [
      SELECT Id, Run__c, Step_Run__c, Assigned_To__c, Status__c
      FROM AI_Approval__c
      WHERE Step_Run__r.Node_Key__c = 'first'
    ];
  }
  @IsTest
  static void unavailableReviewer() {
    User other = reviewer();
    other.IsActive = false;
    update as system other;
    AI_Workflow__c w = AIWorkflowTest.draft();
    w.Definition_JSON__c = graph(other.Id);
    Assert.isFalse(AIWorkflowValidator.validate(w).isValid);
    w.Definition_JSON__c = graph(other.Id)
      .replace(',"userId":"' + other.Id + '"', '');
    Assert.isFalse(AIWorkflowValidator.validate(w).isValid);
  }
  @IsTest
  static void configuration() {
    AI_Workflow__c w = AIWorkflowTest.draft();
    String valid = graph(reviewer().Id);
    w.Definition_JSON__c = valid;
    Assert.isTrue(AIWorkflowValidator.validate(w).isValid);
    for (
      String bad : new List<String>{
        valid.replace('Check', ' '),
        valid.replace('specificUser', 'other'),
        valid.replace('runInitiator', 'specificUser'),
        valid.replace('approved', 'success'),
        valid.replace('Check', 'Bearer private'),
        valid.replace('"First"', '""'),
        graph(UserInfo.getOrganizationId())
      }
    ) {
      w.Definition_JSON__c = bad;
      Assert.isFalse(AIWorkflowValidator.validate(w).isValid, bad);
    }
  }
  @IsTest
  static void notificationFailure() {
    AI_Approval__c a = first();
    AIApprovalNotification.simulateFailure = true;
    new AIApprovalNotification(a.Id).execute(null);
    Assert.areEqual(1, AIApprovalNotification.failures);
    Assert.areEqual(a.Assigned_To__c, AIApprovalNotification.recipient);
    Assert.isTrue(
      AIApprovalNotification.destination.contains(String.valueOf(a.Step_Run__c))
    );
    Assert.isTrue(AIApprovalNotification.body.startsWith('Gate'));
    Assert.isFalse(AIApprovalNotification.body.contains('Check'));
    Assert.areEqual(
      'Waiting for Approval',
      AIRunService.state(a.Run__c).Status__c
    );
    Assert.areEqual(
      1,
      AIApprovalController.inbox('Pending', null, null, null).pending
    );
    Assert.areEqual(
      a.Step_Run__c,
      AIApprovalController.linkedStep(a.Run__c, a.Step_Run__c).Id
    );
    System.runAs(reviewer()) {
      Assert.areEqual(
        0,
        AIApprovalController.inbox('Pending', null, null, null).pending
      );
      try {
        AIApprovalController.linkedStep(a.Run__c, a.Step_Run__c);
        Assert.fail('No shared access');
      } catch (AuraHandledException e) {
        Assert.isNotNull(e.getMessage());
      }
    }
  }
  @IsTest
  static void idle() {
    AI_Approval__c a = first();
    Assert.areEqual(UserInfo.getUserId(), a.Assigned_To__c);
    Assert.areEqual('Pending', a.Status__c);
    AIWorkflowDispatcher.testTime = System.now().addYears(3);
    AIRecoveryService.sweep();
    AIRecoveryService.recover(a.Run__c);
    Assert.isTrue(AIApprovalNotification.scheduled.isEmpty());
    AIWorkflowDispatcher.start(a.Run__c);
    AIWorkflowDispatcher.claim(a.Run__c, a.Run__c);
    AI_Run__c r = AIRunService.state(a.Run__c);
    Assert.areEqual('Waiting for Approval', r.Status__c);
    Assert.areEqual('first', r.Current_Node_Key__c);
    Assert.areEqual('approval:' + a.Id, r.Active_Execution_Key__c);
    Assert.isNull(r.Execution_Deadline__c);
    Assert.isNull(r.Next_Execution_At__c);
    Assert.areEqual(0, r.Total_Tokens__c);
    Assert.areEqual(1, r.Completed_Steps__c);
    Assert.areEqual(1, [SELECT COUNT() FROM AI_Approval__c]);
    Assert.areEqual(2, [SELECT COUNT() FROM AI_Step_Run__c]);
    Assert.areEqual(
      'Waiting for Approval',
      [SELECT Status__c FROM AI_Step_Run__c WHERE Id = :a.Step_Run__c].Status__c
    );
    Assert.areEqual(0, Limits.getQueueableJobs());
    Assert.areEqual(0, Limits.getCallouts());
    Assert.areEqual(
      true,
      AIRunMonitoringService.detail(r.Id, false).get('canCancel')
    );
  }
  @IsTest
  static void approvalOnce() {
    AI_Approval__c a = first();
    AIApprovalService.approve(a.Id, 'ok');
    AI_Run__c run = AIRunService.state(a.Run__c);
    Assert.areEqual('second', run.Current_Node_Key__c);
    Assert.areEqual('dispatch:' + run.Id, run.Active_Execution_Key__c);
    Assert.areEqual(2, run.Completed_Steps__c);
    Assert.areEqual(
      'approved',
      AIExecutionContext.load(run).outputs.get('first').outcome
    );
    Integer writes = Limits.getDmlStatements();
    AIApprovalService.approve(a.Id, 'ok');
    Assert.areEqual(writes, Limits.getDmlStatements());
    Assert.areEqual('Waiting for Approval', executeNext(run.Id));
    AI_Approval__c second = [
      SELECT Id, Assigned_To__c
      FROM AI_Approval__c
      WHERE Status__c = 'Pending'
    ];
    Assert.areEqual(reviewer().Id, second.Assigned_To__c);
    try {
      AIApprovalService.approve(second.Id, null);
      Assert.fail('Creator cannot override');
    } catch (AIApprovalService.ApprovalException e) {
      Assert.isTrue(e.getMessage().contains('assigned'));
    }
    Assert.areEqual(2, [SELECT COUNT() FROM AI_Approval__c]);
    AIApprovalService.approve(a.Id, 'ok');
    Assert.areEqual(
      'Waiting for Approval',
      AIRunService.state(run.Id).Status__c
    );
  }
  @IsTest
  static void recoverContinuation() {
    AI_Approval__c a = first();
    AIApprovalService.approve(a.Id, null);
    executeNext(a.Run__c);
    AI_Approval__c second = [
      SELECT Id
      FROM AI_Approval__c
      WHERE Status__c = 'Pending'
    ];
    System.runAs(reviewer()) {
      Assert.areEqual(
        'Approved',
        AIApprovalService.approve(second.Id, null).Status__c
      );
    }
    AI_Run__c due = AIRunService.state(a.Run__c);
    Assert.areEqual('end', due.Current_Node_Key__c);
    Assert.isNull(due.Active_Execution_Key__c);
    Assert.isNotNull(due.Next_Execution_At__c);
    Test.startTest();
    AIRecoveryService.sweep();
    AIRecoveryService.recover(due.Id);
    Assert.areEqual('Completed', executeNext(due.Id));
    Test.stopTest();
    Assert.areEqual(4, [SELECT COUNT() FROM AI_Step_Run__c]);
  }
  @IsTest
  static void reject() {
    AI_Approval__c a = first();
    AIApprovalService.reject(a.Id, 'Out of scope');
    AIRecoveryService.recover(a.Run__c);
    AICancellationService.cancel(a.Run__c);
    Assert.areEqual('Rejected', AIRunService.state(a.Run__c).Status__c);
    Assert.areEqual(
      'Rejected',
      [SELECT Status__c FROM AI_Requirement__c LIMIT 1].Status__c
    );
    AI_Step_Run__c step = [
      SELECT Status__c, Outcome__c, Output__c
      FROM AI_Step_Run__c
      WHERE Id = :a.Step_Run__c
    ];
    Assert.areEqual('Completed', step.Status__c);
    Assert.areEqual('Rejected', step.Outcome__c);
    Assert.isTrue(step.Output__c.contains(String.valueOf(a.Id)));
    Assert.areEqual(
      'Out of scope',
      AIApprovalService.getApproval(a.Id).Comments__c
    );
    Assert.areEqual(2, [SELECT COUNT() FROM AI_Step_Run__c]);
  }
  @IsTest
  static void cancellation() {
    AI_Approval__c a = first();
    AIRunMonitoringService.cancel(a.Run__c);
    AICancellationService.cancel(a.Run__c);
    try {
      AIApprovalService.approve(a.Id, null);
      Assert.fail('Cannot resume');
    } catch (AIApprovalService.ApprovalException e) {
      Assert.isTrue(e.getMessage().contains('resolved'));
    }
    Assert.areEqual('Cancelled', AIApprovalService.getApproval(a.Id).Status__c);
    Assert.areEqual('Cancelled', AIRunService.state(a.Run__c).Status__c);
    Assert.areEqual(
      'Cancelled',
      [SELECT Status__c FROM AI_Step_Run__c WHERE Id = :a.Step_Run__c].Status__c
    );
  }
  private static void refused(
    AI_Approval__c a,
    String action,
    String comments,
    String expected
  ) {
    try {
      AIApprovalController.decide(
        a.Step_Run__c,
        a.Id,
        action,
        comments,
        null,
        null
      );
      Assert.fail('Decision should fail');
    } catch (AuraHandledException e) {
      Assert.isTrue(e.getMessage().contains(expected), e.getMessage());
    }
  }
  @IsTest
  static void reviewGates() {
    AI_Approval__c a = first();
    AIApprovalReview dto = AIApprovalController.review(a.Step_Run__c);
    Assert.isTrue(dto.canDecide);
    Assert.areEqual(a.Id, dto.approval.Id);
    Assert.isNotNull(dto.reviewer);
    Assert.areEqual(0, dto.sources.size());
    System.runAs(reviewer()) {
      try {
        AIApprovalController.review(a.Step_Run__c);
        Assert.fail('No shared run');
      } catch (AuraHandledException e) {
        Assert.isNotNull(e.getMessage());
      }
    }
    Test.startTest();
    AIApprovalController.decide(
      a.Step_Run__c,
      a.Id,
      'approve',
      'OK',
      null,
      null
    );
    executeNext(a.Run__c);
    AI_Approval__c nextGate = [
      SELECT Id, Step_Run__c
      FROM AI_Approval__c
      WHERE Status__c = 'Pending'
    ];
    Assert.isFalse(AIApprovalController.review(nextGate.Step_Run__c).canDecide);
    refused(nextGate, 'approve', null, 'assigned');
    refused(nextGate, 'requestChanges', 'Do not allow an override', 'assigned');
    AIApprovalReview prior = AIApprovalController.review(a.Step_Run__c);
    Assert.isFalse(prior.canDecide);
    Assert.areEqual('Approved', prior.approval.Status__c);
    Assert.areEqual('OK', prior.approval.Comments__c);
    Assert.isNotNull(prior.decidedBy);
    refused(a, 'reject', 'conflict', 'resolved');
    a.Step_Run__c = nextGate.Step_Run__c;
    refused(a, 'approve', null, 'changed');
    Test.stopTest();
  }
  @IsTest
  static void assignedReviewer() {
    AI_Approval__c a = first();
    AIApprovalService.approve(a.Id, null);
    executeNext(a.Run__c);
    AI_Approval__c second = [
      SELECT Id, Step_Run__c
      FROM AI_Approval__c
      WHERE Status__c = 'Pending'
    ];
    Assert.areEqual(
      0,
      AIApprovalController.inbox('Pending', null, null, null).pending
    );
    Assert.areEqual(
      a.Id,
      AIApprovalController.inbox('Approved', null, null, null).rows[0].Id
    );
    Assert.areEqual(second.Id, AIApprovalNotification.scheduled[0]);
    User other = reviewer();
    insert as system new AI_Run__Share(
      ParentId = a.Run__c,
      UserOrGroupId = other.Id,
      AccessLevel = 'Read',
      RowCause = 'Manual'
    );
    insert as system new AI_Step_Run__Share(
      ParentId = second.Step_Run__c,
      UserOrGroupId = other.Id,
      AccessLevel = 'Read',
      RowCause = 'Manual'
    );
    Test.startTest();
    System.runAs(other) {
      Assert.areEqual(
        second.Id,
        AIApprovalController.inbox('Pending', null, null, null).rows[0].Id
      );
      Assert.isTrue(AIApprovalController.review(second.Step_Run__c).canDecide);
      AIApprovalController.decide(
        second.Step_Run__c,
        second.Id,
        'approve',
        null,
        null,
        null
      );
    }
    Test.stopTest();
    Assert.areEqual(
      other.Id,
      AIApprovalService.getApproval(second.Id).Decision_By__c
    );
  }
  @IsTest
  static void reviewRejection() {
    AI_Approval__c a = first();
    refused(a, 'reject', '   ', 'Comments');
    refused(a, 'requestChanges', 'Revise', 'unavailable');
    AIApprovalController.decide(
      a.Step_Run__c,
      a.Id,
      'reject',
      '  Declined  ',
      null,
      null
    );
    AIApprovalReview result = AIApprovalController.review(a.Step_Run__c);
    Assert.areEqual('Rejected', result.approval.Status__c);
    Assert.areEqual('Declined', result.approval.Comments__c);
    Assert.areEqual('Rejected', AIRunService.state(a.Run__c).Status__c);
  }
  @IsTest
  static void reviewCancelled() {
    AI_Approval__c a = first();
    AICancellationService.cancel(a.Run__c);
    Assert.isFalse(AIApprovalController.review(a.Step_Run__c).canDecide);
    refused(a, 'approve', null, 'resolved');
  }
  @IsTest
  static void atomicity() {
    AI_Approval__c a = first();
    try {
      AIApprovalService.requestChanges(a.Id, 'Revise');
      Assert.fail('Unsupported');
    } catch (AIApprovalService.ApprovalException e) {
      Assert.isTrue(e.getMessage().contains('unavailable'));
    }
    AIWorkflowDispatcher.failEnqueue = true;
    try {
      AIApprovalService.approve(a.Id, null);
      Assert.fail('Dispatch should fail');
    } catch (AIApprovalService.ApprovalException e) {
      Assert.isNotNull(e.getMessage());
    }
    AIWorkflowDispatcher.failEnqueue = false;
    Assert.areEqual('Pending', AIApprovalService.getApproval(a.Id).Status__c);
    Assert.areEqual(
      'Waiting for Approval',
      AIRunService.state(a.Run__c).Status__c
    );
    Assert.areEqual(
      'Waiting for Approval',
      [SELECT Status__c FROM AI_Step_Run__c WHERE Id = :a.Step_Run__c].Status__c
    );
    Assert.areEqual(
      'Approved',
      AIApprovalService.approve(a.Id, null).Status__c
    );
  }
}
