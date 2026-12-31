@IsTest
private class AIRevisionTest {
  private static String graph() {
    return '{"schemaVersion":1,"startNode":"start","nodes":[' +
      '{"id":"start","type":"start","transitions":{"success":"design"}},' +
      '{"id":"design","type":"agent","agentKey":"solution_architect","transitions":{"success":"review","failure":"failed"}},' +
      '{"id":"review","type":"approval","label":"Design review","config":{"assignment":"runInitiator","instructions":"Check design","allowRevision":true,"revisionTargetNodeId":"design","maxRevisions":2},"transitions":{"approved":"dev"}},' +
      '{"id":"dev","type":"agent","agentKey":"developer","transitions":{"success":"qa","failure":"failed"}},' +
      '{"id":"qa","type":"approval","label":"Code review","config":{"assignment":"runInitiator","instructions":"Check code","allowRevision":true,"revisionTargetNodeId":"dev"},"transitions":{"approved":"done"}},' +
      '{"id":"done","type":"end","outcome":"Completed"},{"id":"failed","type":"end","outcome":"Failed"}]}';
  }
  private class Provider implements HttpCalloutMock {
    Integer code;
    String body;
    Provider(Integer status, String answer) {
      code = status;
      body = answer;
    }
    public HttpResponse respond(HttpRequest req) {
      String prompt = req.getBody();
      Assert.isTrue(prompt.contains('Library requirement'));
      if (body == 'original')
        Assert.isFalse(prompt.contains('reviewerFeedback'));
      if (body == 'revised' || body == 'final design') {
        Assert.isTrue(prompt.contains('Revise the previous deliverable'));
        Assert.isTrue(prompt.contains('previousApprovalId'));
        Assert.isTrue(prompt.contains('previousVersionId'));
        Assert.isTrue(prompt.contains('Clarify risks'));
        Assert.isTrue(
          prompt.contains(body == 'revised' ? 'original' : 'revised')
        );
      }
      if (body == 'developer output') {
        Assert.isTrue(prompt.contains('revised'));
        Assert.isFalse(prompt.contains('original design'));
        Assert.isFalse(prompt.contains('Clarify risks'));
      }
      HttpResponse response = new HttpResponse();
      response.setStatusCode(code);
      String value = body == 'original'
        ? 'original design' + 'x'.repeat(33000)
        : body == 'final design' ? 'final design' + 'y'.repeat(33000) : body;
      response.setBody(
        code == 200
          ? '{"id":"mock","model":"resolved","status":"completed","usage":{"input_tokens":10,"output_tokens":5,"total_tokens":15},"output":[{"type":"message","content":[{"type":"output_text","text":"' +
            value +
            '"}]}]}'
          : 'private'
      );
      return response;
    }
  }
  private static String execute(Id runId) {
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
  private static void deliver(Id runId, String value) {
    AIWorkflowDispatcher.simulate = true;
    Test.setMock(HttpCalloutMock.class, new Provider(200, value));
    Assert.areEqual('In Progress', execute(runId));
    AIWorkflowDispatcher.claim(runId, runId);
    Assert.areEqual('Waiting for Approval', execute(runId));
    AIWorkflowDispatcher.claim(runId, runId);
  }
  @future(callout=true)
  private static void deliverLater(Id runId, String value) {
    deliver(runId, value);
  }
  @TestSetup
  static void seed() {
    AIWorkflowTest.grant();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      for (String key : new List<String>{ 'solution_architect', 'developer' })
        insert new AI_Agent__c(
          Name = key,
          Agent_Key__c = key,
          Provider__c = 'OpenAI',
          Is_Active__c = true,
          System_Prompt__c = key,
          User_Prompt_Template__c = 'Read {{requirement}}'
        );
      AI_Workflow__c w = AIWorkflowTest.draft();
      w.Definition_JSON__c = graph();
      w.Max_Retries__c = 1;
      insert w;
      AIWorkflowValidator.Result validation = AIWorkflowService.publish(w.Id);
      Assert.isTrue(validation.isValid, JSON.serialize(validation.errors));
      AI_Requirement__c q = new AI_Requirement__c(
        Name = 'Revision',
        Description__c = 'Library requirement',
        Workflow__c = w.Id
      );
      insert q;
      Id runId = AIRunService.initialize(q.Id);
      AIWorkflowDispatcher.simulate = true;
      AIWorkflowDispatcher.start(runId);
      AIWorkflowDispatcher.claim(runId, runId);
      execute(runId);
      AIWorkflowDispatcher.claim(runId, runId);
      Test.startTest();
      deliverLater(runId, 'original');
      Test.stopTest();
    }
  }
  private static AI_Approval__c pending() {
    AIWorkflowDispatcher.simulate = true;
    return [
      SELECT Id, Run__c, Step_Run__c, Status__c
      FROM AI_Approval__c
      WHERE Status__c = 'Pending'
    ];
  }
  private static void request(AI_Approval__c row) {
    AIApprovalController.decide(
      row.Step_Run__c,
      row.Id,
      'requestChanges',
      'Clarify risks',
      null,
      null
    );
    AIWorkflowDispatcher.claim(row.Run__c, row.Run__c);
  }
  @IsTest
  static void validation() {
    AI_Workflow__c w = AIWorkflowTest.draft();
    w.Definition_JSON__c = graph();
    Assert.isTrue(AIWorkflowValidator.validate(w).isValid);
    for (
      String bad : new List<String>{
        graph().replace('"revisionTargetNodeId":"design",', ''),
        graph().replace('"approved":"dev"', '"rejected":"dev"'),
        graph().replace('"id":"design"', '"id":"deleted"'),
        graph().replace('"success":"design"', '"success":"review"'),
        graph().replace('"maxRevisions":2', '"maxRevisions":0'),
        graph().replace('"maxRevisions":2', '"maxRevisions":11'),
        graph().replace('"maxRevisions":2', '"maxRevisions":1.5'),
        graph().replace('"allowRevision":true', '"allowRevision":false'),
        graph()
          .replace(
            '"revisionTargetNodeId":"design"',
            '"revisionTargetNodeId":"dev"'
          ),
        graph()
          .replace(
            '"revisionTargetNodeId":"design"',
            '"revisionTargetNodeId":"missing"'
          ),
        graph().replace('"failure":"failed"', '"failure":"done"')
      }
    ) {
      w.Definition_JSON__c = bad;
      Assert.isFalse(AIWorkflowValidator.validate(w).isValid, bad);
    }
    w.Definition_JSON__c = graph();
    w.Max_Steps__c = 15;
    Assert.isFalse(AIWorkflowValidator.validate(w).isValid);
  }
  @IsTest
  static void builderVersions() {
    AI_Approval__c gate = pending();
    AI_Run__c run = AIRunService.state(gate.Run__c);
    Id cloneId = AIWorkflowController.createDraftVersion(run.Workflow__c);
    Map<String, Object> editor = AIWorkflowController.editor(cloneId);
    AI_Workflow__c draft = (AI_Workflow__c) editor.get('record');
    Assert.areEqual(graph(), draft.Definition_JSON__c);
    draft.Definition_JSON__c = graph()
      .replace('"revisionTargetNodeId":"design",', '');
    AIWorkflowController.saveDraft(draft, (String) editor.get('revision'));
    editor = AIWorkflowController.editor(cloneId);
    Assert.isFalse(
      AIWorkflowController.publishReviewed(
          cloneId,
          (String) editor.get('revision')
        )
        .isValid
    );
    draft.Definition_JSON__c = graph()
      .replace('Check design', 'New instructions')
      .replace('"maxRevisions":2', '"maxRevisions":1');
    AIWorkflowController.saveDraft(draft, (String) editor.get('revision'));
    editor = AIWorkflowController.editor(cloneId);
    Assert.isTrue(
      AIWorkflowController.publishReviewed(
          cloneId,
          (String) editor.get('revision')
        )
        .isValid
    );
    Assert.areEqual(
      run.Workflow_Snapshot__c,
      AIRunService.state(run.Id).Workflow_Snapshot__c
    );
    AIApprovalReview review = AIApprovalController.review(gate.Step_Run__c);
    Assert.areEqual('Check design', review.approval.Instructions__c);
    Assert.areEqual(2, review.maxRevisions);
    Assert.areEqual(UserInfo.getUserId(), review.approval.Assigned_To__c);
    request(gate);
    Assert.areEqual('design', AIRunService.state(run.Id).Current_Node_Key__c);
  }
  @IsTest
  static void atomicRequest() {
    AI_Approval__c row = pending();
    try {
      AIApprovalService.requestChanges(row.Id, '   ');
      Assert.fail('Missing feedback');
    } catch (AIApprovalService.ApprovalException e) {
      Assert.isTrue(e.getMessage().contains('Comments'));
    }
    AIWorkflowDispatcher.failEnqueue = true;
    try {
      AIApprovalService.requestChanges(row.Id, 'Clarify risks');
      Assert.fail('Enqueue should fail');
    } catch (AIApprovalService.ApprovalException e) {
      Assert.areEqual(row.Id, pending().Id);
    }
    AIWorkflowDispatcher.failEnqueue = false;
    request(row);
    Integer writes = Limits.getDmlStatements();
    AIApprovalService.requestChanges(row.Id, 'Clarify risks');
    Assert.areEqual(writes, Limits.getDmlStatements());
    AIExecutionContext c = AIExecutionContext.load(
      AIRunService.state(row.Run__c)
    );
    Assert.areEqual(1, c.revision.ordinal);
    Assert.areEqual(row.Id, c.revision.approvalId);
    Assert.isFalse(c.outputs.containsKey('design'));
    Assert.areEqual('design', c.currentNode);
    Assert.areEqual(
      2,
      [SELECT COUNT() FROM AI_Step_Run__c WHERE Node_Key__c = 'design']
    );
  }
  @IsTest
  static void successive() {
    AI_Approval__c original = pending();
    AIApprovalReview first = AIApprovalController.review(original.Step_Run__c);
    Assert.areEqual(0, first.revisionNumber);
    request(original);
    Test.startTest();
    deliver(original.Run__c, 'revised');
    AI_Approval__c second = pending();
    Assert.areNotEqual(original.Id, second.Id);
    Assert.areEqual(original.Run__c, second.Run__c);
    AIApprovalReview current = AIApprovalController.review(second.Step_Run__c);
    Assert.areEqual(1, current.remainingRevisions);
    Assert.areEqual(1, current.sources.size());
    Assert.areNotEqual(first.targetStepId, current.targetStepId);
    request(second);
    deliverLater(original.Run__c, 'final design');
    Test.stopTest();
    AI_Approval__c last = pending();
    AIApprovalReview finalReview = AIApprovalController.review(
      last.Step_Run__c
    );
    Assert.areEqual(0, finalReview.remainingRevisions);
    AIApprovalOutput latest = AIApprovalController.deliverable(
      last.Step_Run__c,
      last.Id,
      finalReview.targetStepId
    );
    Assert.isNotNull(latest.versionId);
    Assert.isTrue(latest.body.startsWith('final design'));
    Assert.areEqual(3, [SELECT COUNT() FROM AI_Approval__c]);
    try {
      AIApprovalService.requestChanges(last.Id, 'One more');
      Assert.fail('Limit');
    } catch (AIApprovalService.ApprovalException e) {
      Assert.isTrue(e.getMessage().contains('limit'), e.getMessage());
    }
    Assert.areEqual(last.Id, pending().Id);
    Assert.areEqual(
      'Changes Requested',
      AIApprovalService.getApproval(original.Id).Status__c
    );
    AIApprovalOutput initial = AIApprovalController.deliverable(
      original.Step_Run__c,
      original.Id,
      first.targetStepId
    );
    Assert.isNotNull(initial.versionId);
    Assert.areNotEqual(initial.versionId, latest.versionId);
    Assert.isTrue(initial.body.startsWith('original design'));
    try {
      AIApprovalController.deliverable(
        last.Step_Run__c,
        last.Id,
        first.targetStepId
      );
      Assert.fail('Superseded');
    } catch (AuraHandledException e) {
      Assert.isTrue(e.getMessage().contains('outside'));
    }
  }
  @IsTest
  static void rejectAtLimit() {
    AI_Approval__c original = pending();
    request(original);
    Test.startTest();
    deliver(original.Run__c, 'revised');
    request(pending());
    deliverLater(original.Run__c, 'final design');
    Test.stopTest();
    AI_Approval__c last = pending();
    Assert.areEqual(
      0,
      AIApprovalController.review(last.Step_Run__c).remainingRevisions
    );
    AIApprovalService.reject(last.Id, 'Decline');
    Assert.areEqual('Rejected', AIRunService.state(last.Run__c).Status__c);
  }
  @IsTest
  static void downstream() {
    AI_Approval__c row = pending();
    request(row);
    Test.startTest();
    deliver(row.Run__c, 'revised');
    AI_Approval__c second = pending();
    Assert.areEqual(second.Id, AIApprovalNotification.scheduled[0]);
    new AIApprovalNotification(second.Id).execute(null);
    Assert.isTrue(AIApprovalNotification.body.contains('Revision 1'));
    AIApprovalService.approve(second.Id, null);
    AIWorkflowDispatcher.claim(row.Run__c, row.Run__c);
    deliverLater(row.Run__c, 'developer output');
    Test.stopTest();
    AI_Approval__c next = pending();
    AIApprovalReview review = AIApprovalController.review(next.Step_Run__c);
    Assert.areEqual(0, review.revisionNumber);
    Assert.areEqual(3, review.remainingRevisions);
    Assert.areEqual('developer', review.targetAgent);
    Assert.areEqual(2, review.sources.size());
    request(next);
    AIExecutionContext c = AIExecutionContext.load(
      AIRunService.state(next.Run__c)
    );
    Assert.areEqual(1, c.revision.ordinal);
    Assert.areEqual('dev', c.currentNode);
    Assert.areEqual('revised', c.getOutput('design'));
  }
  @IsTest
  static void retry() {
    AI_Approval__c row = pending();
    request(row);
    Test.startTest();
    Test.setMock(HttpCalloutMock.class, new Provider(429, 'busy'));
    execute(row.Run__c);
    AI_Run__c run = AIRunService.state(row.Run__c);
    Assert.areEqual(1, AIExecutionContext.load(run).revision.ordinal);
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM AI_Approval__c WHERE Status__c = 'Pending']
    );
    AIWorkflowDispatcher.testTime = run.Next_Execution_At__c.addSeconds(1);
    AIRecoveryService.recover(run.Id);
    AIWorkflowDispatcher.claim(run.Id, run.Id);
    deliverLater(run.Id, 'revised');
    Test.stopTest();
    Assert.areEqual(
      1,
      AIApprovalController.review(pending().Step_Run__c).revisionNumber
    );
    Assert.areEqual(
      3,
      [SELECT COUNT() FROM AI_Step_Run__c WHERE Node_Key__c = 'design']
    );
  }
  @IsTest
  static void failRevision() {
    AI_Approval__c row = pending();
    request(row);
    Test.startTest();
    Test.setMock(HttpCalloutMock.class, new Provider(400, 'bad'));
    execute(row.Run__c);
    Test.stopTest();
    Assert.areEqual('Failed', AIRunService.state(row.Run__c).Status__c);
    Assert.areEqual(
      'Changes Requested',
      AIApprovalService.getApproval(row.Id).Status__c
    );
    Assert.areEqual(1, [SELECT COUNT() FROM AI_Approval__c]);
  }
  @IsTest
  static void cancelRevision() {
    AI_Approval__c row = pending();
    request(row);
    AICancellationService.cancel(row.Run__c);
    AIRecoveryService.recover(row.Run__c);
    Assert.areEqual('Cancelled', AIRunService.state(row.Run__c).Status__c);
    Assert.areEqual(
      'Changes Requested',
      AIApprovalService.getApproval(row.Id).Status__c
    );
    Assert.areEqual(1, [SELECT COUNT() FROM AI_Approval__c]);
  }
}
