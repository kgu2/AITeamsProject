@IsTest
private class AIAsyncWorkflowTest {
  @TestSetup
  static void prepare() {
    AIWorkflowTest.grant();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      for (
        String key : new List<String>{
          'business_analyst',
          'solution_architect'
        }
      ) {
        insert new AI_Agent__c(
          Name = key,
          Agent_Key__c = key,
          Provider__c = 'OpenAI',
          Is_Active__c = true,
          System_Prompt__c = key,
          User_Prompt_Template__c = key == 'business_analyst'
            ? 'Read {{requirement}}'
            : 'Design {{businessRequirements}}'
        );
      }
      AI_Workflow__c w = AIWorkflowTest.draft();
      w.Max_Retries__c = 1;
      insert w;
      Assert.isTrue(AIWorkflowService.publish(w.Id).isValid);
      AI_Requirement__c q = new AI_Requirement__c(
        Name = 'Async',
        Workflow__c = w.Id,
        Description__c = 'Synthetic library'
      );
      insert q;
      Id run = AIRunService.initialize(q.Id);
      AIWorkflowDispatcher.simulate = true;
      AIWorkflowDispatcher.start(run);
      AIWorkflowDispatcher.claim(run, run);
      AI_Step_Run__c first = step(run);
      executeStep(first);
      AIWorkflowDispatcher.claim(run, run);
    }
  }
  private static Id current() {
    AIWorkflowDispatcher.simulate = true;
    return [SELECT Id FROM AI_Run__c LIMIT 1].Id;
  }
  private static AI_Step_Run__c step(Id run) {
    return AIWorkflowDispatcher.attempt(
      AIRunService.state(run).Active_Execution_Key__c
    );
  }
  private static String executeStep(AI_Step_Run__c s) {
    return AIRunService.executeClaim(
      s.Run__c,
      s.Execution_Key__c,
      s.Execution_Token__c,
      (Id) s.Async_Job_Id__c
    );
  }
  private class Mock implements HttpCalloutMock {
    Integer code;
    Id cancelId;
    Boolean large = false;
    Mock(Integer code) {
      this.code = code;
    }
    public HttpResponse respond(HttpRequest request) {
      Assert.areEqual(0, Limits.getDmlStatements());
      Assert.isTrue(request.getBody().contains('Synthetic library'));
      if (request.getBody().contains('solution_architect'))
        Assert.isTrue(request.getBody().contains('BA data'));
      if (cancelId != null)
        AICancellationService.cancel(cancelId);
      HttpResponse res = new HttpResponse();
      res.setStatusCode(code);
      res.setHeader('Retry-After', '125');
      res.setBody(
        code == 200
          ? '{"id":"mock","model":"resolved","status":"completed","usage":{"input_tokens":10,"output_tokens":5,"total_tokens":15},"output":[{"type":"message","content":[{"type":"output_text","text":"BA data"}]}]}'
          : 'private response'
      );
      if (large)
        res.setBody(res.getBody().replace('BA data', 'x'.repeat(33000)));
      return res;
    }
  }
  @IsTest
  static void jobIdForms() {
    Id run = current();
    String shortId = String.valueOf(run).left(15);
    Assert.isTrue(
      AIWorkflowDispatcher.matchesDispatch('dispatch:' + shortId, run)
    );
    Assert.isTrue(
      AIWorkflowDispatcher.matchesDispatch('recover:' + run, (Id) shortId)
    );
    AI_Step_Run__c claimed = step(run);
    claimed.Async_Job_Id__c = shortId;
    Assert.isTrue(
      AIWorkflowDispatcher.owns(
        AIRunService.state(run),
        claimed,
        claimed.Execution_Token__c,
        run
      )
    );
  }
  @IsTest
  static void handoff() {
    Id run = current();
    AI_Step_Run__c ba = step(run);
    AIWorkflowDispatcher.start(run);
    AIWorkflowDispatcher.claim(run, run);
    Assert.areEqual(2, [SELECT COUNT() FROM AI_Step_Run__c]);
    Test.startTest();
    Test.setMock(HttpCalloutMock.class, new Mock(200));
    AIRunService.executeClaim(run, ba.Execution_Key__c, 'stale', run);
    Assert.areEqual(0, Limits.getCallouts());
    executeStep(ba);
    executeStep(ba);
    Assert.areEqual(1, Limits.getCallouts());
    Assert.areEqual('architect', AIRunService.state(run).Current_Node_Key__c);
    AIWorkflowDispatcher.claim(run, run);
    architect(run);
    Test.stopTest();
    Assert.areEqual('completed', AIRunService.state(run).Current_Node_Key__c);
    AIWorkflowDispatcher.claim(run, run);
    Assert.areEqual('Completed', executeStep(step(run)));
    Assert.areEqual(30, AIRunService.state(run).Total_Tokens__c);
    Assert.areEqual(30, AIRunMonitoringService.dashboard().get('tokens'));
    Assert.areEqual(
      'BA data',
      AIRunMonitoringService.inspect(run, ba.Id).get('output')
    );
    Assert.areEqual(
      'Completed',
      [SELECT Status__c FROM AI_Requirement__c LIMIT 1].Status__c
    );
  }
  @future(callout=true)
  private static void architect(Id run) {
    AIWorkflowDispatcher.simulate = true;
    Test.setMock(HttpCalloutMock.class, new Mock(200));
    executeStep(step(run));
  }
  @IsTest
  static void retry() {
    Id run = current();
    AI_Step_Run__c ba = step(run);
    Test.startTest();
    Test.setMock(HttpCalloutMock.class, new Mock(429));
    executeStep(ba);
    Test.stopTest();
    AI_Run__c row = AIRunService.state(run);
    Assert.areEqual('ba', row.Current_Node_Key__c);
    Assert.areEqual(1, row.Completed_Steps__c);
    Assert.isTrue(row.Next_Execution_At__c > System.now().addSeconds(110));
    AIWorkflowDispatcher.start(run);
    Assert.isNull(AIRunService.state(run).Active_Execution_Key__c);
    AIWorkflowDispatcher.testTime = row.Next_Execution_At__c.addSeconds(1);
    AIRecoveryService.recover(run);
    AIWorkflowDispatcher.claim(run, run);
    AI_Step_Run__c second = step(run);
    Assert.areEqual(2, second.Attempt_Number__c);
    Map<String, Object> history = AIRunMonitoringService.detail(run, true);
    Assert.areEqual(1, history.get('retries'));
    List<AI_Step_Run__c> attempts = (List<AI_Step_Run__c>) history.get(
      'attempts'
    );
    Assert.areEqual(ba.Id, attempts[1].Id);
    Assert.areEqual('Failed', attempts[1].Status__c);
    Assert.areEqual(attempts[0].Sequence__c, attempts[1].Sequence__c);
    Assert.areNotEqual(ba.Execution_Token__c, second.Execution_Token__c);
    executeStep(ba);
    Assert.areEqual(second.Id, step(run).Id);
    Assert.areEqual(row.Max_Tokens__c, AIRunService.state(run).Max_Tokens__c);
    Assert.areEqual(
      row.Execution_Deadline__c,
      AIRunService.state(run).Execution_Deadline__c
    );
  }
  @IsTest
  static void largeOutput() {
    Id run = current();
    AI_Step_Run__c ba = step(run);
    Mock provider = new Mock(200);
    provider.large = true;
    Test.startTest();
    Test.setMock(HttpCalloutMock.class, provider);
    executeStep(ba);
    Test.stopTest();
    AIExecutionContext c = AIExecutionContext.load(AIRunService.state(run));
    Assert.isNotNull(c.outputs.get('ba').versionId);
    Assert.areEqual('x'.repeat(33000), c.getOutput('ba'));
    Assert.isNotNull(
      AIRunMonitoringService.inspect(run, ba.Id).get('outputFile')
    );
  }
  @IsTest
  static void retrySuccess() {
    Id run = current();
    Test.startTest();
    Test.setMock(HttpCalloutMock.class, new Mock(429));
    executeStep(step(run));
    AIWorkflowDispatcher.testTime = AIRunService.state(run)
      .Next_Execution_At__c.addSeconds(1);
    AIRecoveryService.recover(run);
    AIWorkflowDispatcher.claim(run, run);
    architect(run);
    Test.stopTest();
    AI_Run__c row = AIRunService.state(run);
    Assert.areEqual('architect', row.Current_Node_Key__c);
    Assert.areEqual(15, row.Total_Tokens__c);
    Assert.areEqual(
      2,
      [
        SELECT COUNT()
        FROM AI_Step_Run__c
        WHERE Run__c = :run AND Node_Key__c = 'ba'
      ]
    );
  }
  @IsTest
  static void independentVersions() {
    Id first = current();
    AI_Step_Run__c original = step(first);
    Id v1 = [SELECT Id FROM AI_Workflow__c LIMIT 1].Id;
    Test.startTest();
    Id v2 = AIWorkflowService.cloneDraft(v1);
    update new AI_Workflow__c(Id = v2, Max_Retries__c = 0);
    Assert.isTrue(AIWorkflowService.publish(v2).isValid);
    AIWorkflowService.archive(v1);
    AI_Requirement__c q = new AI_Requirement__c(
      Name = 'Separate',
      Description__c = 'Second request',
      Workflow__c = v2
    );
    insert q;
    Id second = AIRunService.initialize(q.Id);
    AIWorkflowDispatcher.start(second);
    AIWorkflowDispatcher.claim(second, second);
    Assert.areEqual(
      0,
      AIExecutionContext.load(AIRunService.state(second)).maxRetries
    );
    AICancellationService.cancel(second);
    Test.stopTest();
    AIExecutionContext c = AIExecutionContext.load(AIRunService.state(first));
    Assert.areEqual('TEST_V1', c.metadata.get('version'));
    Assert.areEqual(1, c.maxRetries);
    Assert.areEqual('Synthetic library', c.requirement.Description__c);
    Assert.areEqual(original.Id, step(first).Id);
    Assert.areEqual('Queued', step(first).Status__c);
  }
  @IsTest
  static void retryExhaustion() {
    Id run = current();
    Test.startTest();
    Test.setMock(HttpCalloutMock.class, new Mock(429));
    executeStep(step(run));
    AIWorkflowDispatcher.testTime = AIRunService.state(run)
      .Next_Execution_At__c.addSeconds(1);
    AIRecoveryService.recover(run);
    AIWorkflowDispatcher.claim(run, run);
    exhaust(run);
    Test.stopTest();
    AI_Run__c row = AIRunService.state(run);
    Assert.areEqual('failed', row.Current_Node_Key__c);
    Assert.isNull(row.Next_Execution_At__c);
    Assert.areEqual(
      2,
      [
        SELECT COUNT()
        FROM AI_Step_Run__c
        WHERE Status__c = 'Failed' AND Node_Key__c = 'ba'
      ]
    );
  }
  @future(callout=true)
  private static void exhaust(Id run) {
    AIWorkflowDispatcher.simulate = true;
    Test.setMock(HttpCalloutMock.class, new Mock(429));
    executeStep(step(run));
  }
  @IsTest
  static void schedule() {
    Test.startTest();
    Id job = System.schedule(
      'Reconciliation test',
      '0 0 * * * ?',
      new AIRecoveryScheduler()
    );
    Assert.isNotNull(job);
    Test.stopTest();
  }
  @IsTest
  static void retryCancellation() {
    Id run = current();
    Test.startTest();
    Test.setMock(HttpCalloutMock.class, new Mock(503));
    executeStep(step(run));
    Test.stopTest();
    Assert.isNotNull(AIRunService.state(run).Next_Execution_At__c);
    AICancellationService.cancel(run);
    AIWorkflowDispatcher.testTime = System.now().addMinutes(10);
    AIRecoveryService.recover(run);
    Assert.areEqual('Cancelled', AIRunService.state(run).Status__c);
    Assert.isNull(AIRunService.state(run).Next_Execution_At__c);
  }
  @IsTest
  static void lostDispatch() {
    Id run = current();
    Id req = AIRunService.state(run).Requirement__c;
    AICancellationService.cancel(run);
    Id nextRun = AIRunService.initialize(req);
    AIWorkflowDispatcher.start(nextRun);
    AIWorkflowDispatcher.testTime = System.now().addMinutes(10);
    AIRecoveryService.recover(nextRun);
    Assert.isTrue(
      AIRunService.state(nextRun).Active_Execution_Key__c.startsWith('recover:')
    );
    AIWorkflowDispatcher.testTime = System.now().addMinutes(20);
    AIRecoveryService.recover(nextRun);
    Assert.areEqual(
      'DISPATCH_LOST',
      AIRunService.state(nextRun).Error_Details__c
    );
  }
  @IsTest
  static void permanent() {
    Id run = current();
    Test.startTest();
    Test.setMock(HttpCalloutMock.class, new Mock(401));
    executeStep(step(run));
    Test.stopTest();
    Assert.areEqual('failed', AIRunService.state(run).Current_Node_Key__c);
    AI_Step_Run__c failed = [
      SELECT Error_Code__c, Is_Retryable__c, Next_Retry_At__c
      FROM AI_Step_Run__c
      WHERE Status__c = 'Failed'
    ];
    Assert.areEqual('HTTP_401', failed.Error_Code__c);
    Assert.isFalse(failed.Is_Retryable__c);
    Assert.isNull(failed.Next_Retry_At__c);
  }
  @IsTest
  static void policy() {
    AINodeResult r = AINodeResult.failure('temporary', false);
    r.metadata.put('errorCode', 'HTTP_503');
    Assert.isTrue(
      AIRetryService.eligible(r, 2, 2) > AIRetryService.eligible(r, 1, 2)
    );
    Assert.isNull(AIRetryService.eligible(r, 3, 2));
    Assert.isNull(AIRetryService.eligible(r, 1, 0));
    Assert.areEqual(0, AIRetryService.retryAfter('bad'));
    Assert.areEqual(
      0,
      AIRetryService.retryAfter('Sun, 06 Nov 1994 08:49:37 GMT')
    );
    Assert.isFalse(AIRetryService.transientCode('HTTP_403'));
    Assert.isFalse(AIRetryService.transientCode('TRANSPORT_UNCERTAIN'));
  }
  @IsTest
  static void cancel() {
    Id run = current();
    AI_Step_Run__c ba = step(run);
    AICancellationService.cancel(run);
    AICancellationService.cancel(run);
    Assert.areEqual('Cancelled', executeStep(ba));
    Assert.areEqual(
      'Cancelled',
      AIWorkflowDispatcher.attempt(ba.Execution_Key__c).Status__c
    );
    Assert.areEqual(0, Limits.getCallouts());
  }
  @IsTest
  static void cancelDuringCall() {
    Id run = current();
    Mock m = new Mock(200);
    m.cancelId = run;
    Test.startTest();
    Test.setMock(HttpCalloutMock.class, m);
    executeStep(step(run));
    Test.stopTest();
    Assert.areEqual('Cancelled', AIRunService.state(run).Status__c);
    Assert.areEqual(0, AIRunService.state(run).Total_Tokens__c);
  }
  @IsTest
  static void stale() {
    Id run = current();
    AI_Step_Run__c ba = step(run);
    AIRecoveryService.recover(run);
    Assert.areEqual('In Progress', AIRunService.state(run).Status__c);
    AIWorkflowDispatcher.testTime = System.now().addMinutes(10);
    AIRecoveryService.recover(run);
    Assert.areEqual(
      'EXTERNAL_OUTCOME_UNKNOWN',
      AIRunService.state(run).Error_Details__c
    );
    Assert.areEqual('Failed', executeStep(ba));
  }
  @IsTest
  static void deadline() {
    Id run = current();
    AIWorkflowDispatcher.testTime = System.now().addHours(3);
    AIRecoveryService.recover(run);
    Assert.areEqual('DEADLINE', AIRunService.state(run).Error_Details__c);
    new AIRecoveryScheduler().execute(null);
  }
  @IsTest
  static void finalizerGuard() {
    Id run = current();
    AI_Step_Run__c ba = step(run);
    AIWorkflowDispatcher.reconcile(
      run,
      ba.Execution_Key__c,
      'obsolete',
      run,
      false
    );
    Assert.areEqual('In Progress', AIRunService.state(run).Status__c);
    new AIExecutionFinalizer(run, ba.Execution_Key__c, ba.Execution_Token__c)
      .complete(ParentJobResult.UNHANDLED_EXCEPTION, run, null);
    AIWorkflowDispatcher.reconcile(
      run,
      ba.Execution_Key__c,
      ba.Execution_Token__c,
      run,
      false
    );
    Assert.areEqual('Failed', AIRunService.state(run).Status__c);
  }
  @IsTest
  static void realDispatchAndCancel() {
    Id run = current();
    Id req = AIRunService.state(run).Requirement__c;
    AICancellationService.cancel(run);
    Id nextRun = AIRunService.initialize(req, 1500);
    Assert.areEqual(1500, AIRunService.state(nextRun).Max_Tokens__c);
    AIWorkflowDispatcher.simulate = false;
    Test.startTest();
    AIWorkflowDispatcher.start(nextRun);
    AIWorkflowDispatcher.start(nextRun);
    Assert.areEqual(1, Limits.getQueueableJobs());
    AICancellationService.cancel(nextRun);
    Test.stopTest();
    Assert.areEqual('Cancelled', AIRunService.state(nextRun).Status__c);
  }
  @IsTest
  static void recoverFlagged() {
    Id run = current();
    AIRunService.requestCancellation(run);
    new AIRecoveryScheduler().execute(null);
    Assert.areEqual('Cancelled', AIRunService.state(run).Status__c);
  }
  @IsTest
  static void jobs() {
    Id run = current();
    AI_Step_Run__c ba = step(run);
    Test.startTest();
    Id job = System.enqueueJob(
      new AIWorkflowExecutionQueueable(
        run,
        ba.Execution_Key__c,
        ba.Execution_Token__c
      )
    );
    System.enqueueJob(new AIWorkflowDispatchQueueable(run));
    Assert.isTrue(AIRecoveryService.isLive(job));
    Test.stopTest();
    Assert.areEqual('Queued', step(run).Status__c);
  }
  @IsTest
  static void regexFailureDoesNotReplay() {
    Id run = current();
    AI_Step_Run__c ba = step(run);
    new AIExecutionFinalizer(run, ba.Execution_Key__c, ba.Execution_Token__c)
      .complete(
        ParentJobResult.UNHANDLED_EXCEPTION,
        run,
        new AIExecutionContext.ExecutionException('Regex too complicated')
      );
    AIRecoveryService.recover(run);
    Assert.areEqual('Failed', AIRunService.state(run).Status__c);
    Assert.areEqual(
      'REGEX_LIMIT_OUTCOME_UNKNOWN',
      AIRunService.state(run).Error_Details__c
    );
  }
}
