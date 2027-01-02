@IsTest
public class AIGitPullTest {
  @TestSetup
  static void setup() {
    AIGitPublicationTest.setupWorkflow(true);
  }
  public virtual class Mock extends AIGitPublicationTest.Mock {
    public String mode, description;
    public Integer posts = 0;
    // Set for workflows with recorded validation, QA and review evidence.
    public Boolean verified = false;
    public virtual override HttpResponse respond(HttpRequest req) {
      String url = req.getEndpoint();
      if (!url.contains('/pulls'))
        return super.respond(req);
      HttpResponse res = new HttpResponse();
      res.setStatusCode(200);
      if (url.contains('/pulls?')) {
        Assert.isTrue(
          url.contains('state=all') &&
            (url.contains('base=main') || url.contains('per_page=1')) &&
            url.contains('head=org')
        );
        res.setBody(
          description == null && mode != 'conflict' ? '[]' : '[{"number":7}]'
        );
      } else if (req.getMethod() == 'POST') {
        posts++;
        Assert.areEqual(1, posts);
        AIGitPull.Request data = (AIGitPull.Request) JSON.deserialize(
          req.getBody(),
          AIGitPull.Request.class
        );
        if (!verified)
          Assert.areEqual('Proposal', data.title);
        Assert.areEqual(true, data.draft);
        Assert.areEqual('main', data.base);
        Assert.areEqual(AIGitPublicationTest.saved().branch, data.head);
        description = data.body;
        Assert.isFalse(description.contains('"content"'));
        if (!verified)
          Assert.isTrue(
            description.contains('Reviewed') &&
            description.contains('did not run')
          );
        if (mode == 'cancelPost')
          AICancellationService.cancel(AIGitPublicationTest.saved().run);
        if (mode == 'timeout')
          throw new CalloutException('timeout');
        if (mode == 'forbidden')
          res.setStatusCode(403);
        else
          res.setStatusCode(201);
        res.setBody('{"number":7}');
      } else if (url.contains('/files?')) {
        res.setBody(
          mode == 'files' ? '[]' : AIGitPublicationTest.published(mode)
        );
      } else if (url.contains('/commits?')) {
        res.setBody(
          '[{"sha":"' + AIGitPublicationTest.saved().revision + '"}]'
        );
      } else {
        Assert.isTrue(url.endsWith('/pulls/7'));
        if (mode == 'missing') {
          res.setStatusCode(404);
          res.setBody('{}');
          return res;
        }
        AIGitPublication.State s = AIGitPublicationTest.saved();
        String repo = '{"id":14,"full_name":"org/demo"}';
        res.setBody(
          '{"number":7,"body":' +
            JSON.serialize(description ?? 'other') +
            ',"title":"Proposal","draft":' +
            (mode != 'open') +
            ',"merged":' +
            (mode == 'merged') +
            ',"state":"' +
            (mode == 'closed' || mode == 'merged' ? 'closed' : 'open') +
            '","created_at":"2026-01-01T00:00:00Z","head":{"ref":"' +
            s.branch +
            '","sha":"' +
            (mode == 'head' ? 'bad' : s.revision) +
            '","repo":' +
            repo +
            '},"base":{"ref":"' +
            (mode == 'base' ? 'other' : 'main') +
            '","sha":"' +
            (s.targetSnapshot ?? s.snap).commitSha +
            '","repo":' +
            repo +
            '}}'
        );
      }
      return res;
    }
  }
  @future(callout=true)
  static void advance(Id run, Boolean dispatch) {
    AIWorkflowDispatcher.simulate = true;
    Test.setMock(HttpCalloutMock.class, new Mock());
    String status = AIGitPublicationTest.step(run);
    Assert.areEqual(
      'In Progress',
      status,
      AIRunService.state(run).Error_Details__c ?? 'checkpoint'
    );
    if (dispatch)
      AIWorkflowDispatcher.claim(run, run);
  }
  @future(callout=true)
  static void complete(Id run) {
    AIWorkflowDispatcher.simulate = true;
    Mock api = new Mock();
    api.mode = 'normal';
    Test.setMock(HttpCalloutMock.class, api);
    Assert.areEqual('In Progress', AIGitPublicationTest.step(run));
    Assert.areEqual(1, api.posts);
    AIWorkflowDispatcher.claim(run, run);
    Assert.areEqual('Completed', AIGitPublicationTest.step(run));
  }
  static Id prepare() {
    return prepare(false);
  }
  static Id prepare(Boolean finish) {
    return prepareMode(finish ? 'finish' : 'none');
  }
  @future(callout=true)
  static void deniedAndResume(Id run) {
    AIWorkflowDispatcher.simulate = true;
    Mock api = new Mock();
    api.mode = 'forbidden';
    Test.setMock(HttpCalloutMock.class, api);
    AI_Step_Run__c claim = AIWorkflowDispatcher.attempt(
      AIRunService.state(run).Active_Execution_Key__c
    );
    Assert.areEqual('Failed', AIGitPublicationTest.step(run));
    Assert.areEqual(
      true,
      AIRunMonitoringService.inspect(run, claim.Id).get('canRetryPull')
    );
    try {
      AIRunController.retryPull(
        run,
        AIGitPublicationTest.saved().publicationStep
      );
      Assert.fail('Wrong step');
    } catch (AuraHandledException expected) {
    }
    AIRunController.retryPull(run, claim.Id);
    try {
      AIRunController.retryPull(run, claim.Id);
      Assert.fail('Repeated retry');
    } catch (AuraHandledException expected) {
    }
    AIWorkflowDispatcher.claim(run, run);
  }
  static Id prepareMode(String mode) {
    AIGitPublication.State s = AIGitPublicationTest.saved();
    AIApprovalService.approve(s.approval, 'Approved');
    AIWorkflowDispatcher.claim(s.run, s.run);
    Test.startTest();
    advance(s.run, false);
    advance(s.run, false);
    advance(s.run, false);
    advance(s.run, false);
    advance(s.run, true);
    advance(s.run, false);
    if (mode == 'retry')
      deniedAndResume(s.run);
    if (mode == 'finish') {
      complete(s.run);
      for (
        String state : new List<String>{
          'open',
          'closed',
          'merged',
          'head',
          'base',
          'missing'
        }
      )
        refreshOnce(s.run, state);
    }
    Test.stopTest();
    Assert.areEqual('Verified', AIGitPublicationTest.saved().phase);
    return s.run;
  }
  static void exercise(String mode, String expected) {
    Id run = prepare();
    Mock api = new Mock();
    api.mode = mode;
    Test.setMock(HttpCalloutMock.class, api);
    AI_Step_Run__c claim = AIWorkflowDispatcher.attempt(
      AIRunService.state(run).Active_Execution_Key__c
    );
    AIRunService.executeClaim(run, claim.Execution_Key__c, 'stale', run);
    Assert.areEqual(0, api.posts);
    String status = AIGitPublicationTest.step(run);
    AI_Run__c fresh = AIRunService.state(run);
    if (expected != null) {
      Assert.areEqual('Failed', status);
      Assert.areEqual(expected, fresh.Error_Details__c);
      return;
    }
    Assert.areEqual(
      'In Progress',
      status,
      fresh.Error_Details__c ?? 'creation'
    );
    AIRunService.executeClaim(
      run,
      claim.Execution_Key__c,
      claim.Execution_Token__c,
      run
    );
    Assert.areEqual(1, api.posts);
    AIWorkflowDispatcher.claim(run, run);
    Assert.areEqual('Completed', AIGitPublicationTest.step(run));
    Assert.isTrue(
      AIRunController.pullStatus(run, claim.Id, false).contains('Draft')
    );
    Assert.areEqual('Completed', AIRunService.state(run).Status__c);
  }
  @IsTest
  static void refresh() {
    Id run = prepare(true);
    Assert.areEqual('Completed', AIRunService.state(run).Status__c);
  }
  @future(callout=true)
  static void refreshOnce(Id run, String state) {
    AI_Step_Run__c claim = [
      SELECT Id
      FROM AI_Step_Run__c
      WHERE Run__c = :run AND Node_Type__c = 'createPullRequest'
      LIMIT 1
    ];
    Mock api = new Mock();
    Test.setMock(HttpCalloutMock.class, api);

    api.mode = state;
    AIGitPull.Result result = (AIGitPull.Result) JSON.deserialize(
      AIRunController.pullStatus(run, claim.Id, true),
      AIGitPull.Result.class
    );
    Assert.areEqual(
      state == 'missing'
        ? 'Failed'
        : state == 'base' ||
            state == 'head'
            ? 'Out of Sync'
            : state.capitalize(),
      result.status,
      result.error ?? state
    );
    Assert.areEqual('Completed', AIRunService.state(run).Status__c);
  }
  @IsTest
  static void retryOnlyPR() {
    Id run = prepareMode('retry');
    AIGitPublication.State priorPublication = AIGitPublicationTest.saved();
    AI_Step_Run__c claim = AIWorkflowDispatcher.attempt(
      AIRunService.state(run).Active_Execution_Key__c
    );
    Assert.areEqual(2, claim.Attempt_Number__c);
    Assert.areEqual('createPullRequest', claim.Node_Type__c);
    Mock api = new Mock();
    Test.setMock(HttpCalloutMock.class, api);
    Assert.areEqual('In Progress', AIGitPublicationTest.step(run));
    Assert.areEqual(1, api.posts);
    Assert.areEqual(
      priorPublication.revision,
      AIGitPublicationTest.saved().revision
    );
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM AI_Step_Run__c
        WHERE Run__c = :run AND Node_Type__c = 'publishChanges'
      ]
    );
  }
  @future(callout=true)
  static void interruptAndContinue(Id run) {
    AIWorkflowDispatcher.simulate = true;
    AIWorkflowDispatcher.testTime = System.now().addHours(3);
    AIWorkflowDispatcher.reconcile(run, null, null, null, false);
    AIWorkflowDispatcher.testTime = null;
    Assert.areEqual('DEADLINE', AIRunService.state(run).Error_Details__c);
    AIRunService.resume(run);
    AIWorkflowDispatcher.claim(run, run);
  }
  @IsTest
  static void continuesAnInterruptedPublication() {
    AIGitPublication.State s = AIGitPublicationTest.saved();
    AIApprovalService.approve(s.approval, 'Approved');
    AIWorkflowDispatcher.claim(s.run, s.run);
    Test.startTest();
    advance(s.run, false);
    advance(s.run, false);
    interruptAndContinue(s.run);
    advance(s.run, false);
    advance(s.run, false);
    advance(s.run, true);
    Test.stopTest();
    AIGitPublication.State done = AIGitPublicationTest.saved();
    Assert.areEqual('Verified', done.phase);
    List<AI_Step_Run__c> attempts = [
      SELECT Id, Status__c
      FROM AI_Step_Run__c
      WHERE Run__c = :s.run AND Node_Type__c = 'publishChanges'
      ORDER BY Attempt_Number__c
    ];
    Assert.areEqual(2, attempts.size());
    Assert.areEqual('Failed', attempts[0].Status__c);
    Assert.areEqual('Completed', attempts[1].Status__c);
    Assert.areEqual(attempts[1].Id, done.publicationStep);
    Assert.areEqual(1, [SELECT COUNT() FROM AI_Approval__c]);
  }
  @IsTest
  static void cancellationAfterPost() {
    Id run = prepare();
    AI_Step_Run__c claim = AIWorkflowDispatcher.attempt(
      AIRunService.state(run).Active_Execution_Key__c
    );
    Mock api = new Mock();
    api.mode = 'cancelPost';
    Test.setMock(HttpCalloutMock.class, api);
    Assert.areEqual('Cancelled', AIGitPublicationTest.step(run));
    Assert.areEqual(1, api.posts);
    Assert.isTrue(
      [SELECT Output__c FROM AI_Step_Run__c WHERE Id = :claim.Id]
        .Output__c.contains('pull/7')
    );
    Assert.areEqual('Verified', AIGitPublicationTest.saved().phase);
  }
  @IsTest
  static void dependencies() {
    AI_Workflow__c w = AIWorkflowTest.draft();
    String graph = [SELECT Definition_JSON__c FROM AI_Workflow__c LIMIT 1]
    .Definition_JSON__c;
    for (
      String bad : new List<String>{
        graph.replace('"sourceNodeId":"review"', '"sourceNodeId":"qa"'),
        graph.replace('"contextNodeIds":["qa"]', '"contextNodeIds":["dev"]'),
        graph.replace(
          '"contextNodeIds":["qa"]',
          '"contextNodeIds":["missing"]'
        ),
        graph.replace(',"changeSetSourceNodeId":"dev"', ''),
        graph.replace('"failure":"failed"', '"failure":"pub"'),
        graph.replace('"id":"done"', '"id":"QA"')
      }
    ) {
      w.Definition_JSON__c = bad;
      Assert.isFalse(AIWorkflowValidator.validate(w).isValid, bad);
    }
  }
  @IsTest
  static void success() {
    exercise('normal', null);
  }
  @IsTest
  static void uncertain() {
    exercise('timeout', null);
  }
  @IsTest
  static void unrelated() {
    exercise('conflict', 'UNRELATED_PR_CONFLICT');
  }
  @IsTest
  static void denied() {
    exercise('forbidden', 'FORBIDDEN');
  }
  @IsTest
  static void files() {
    exercise('files', 'PR_FILES_MISMATCH');
  }
  @IsTest
  static void closed() {
    exercise('closed', 'PR_ALREADY_CLOSED');
  }
  @IsTest
  static void merged() {
    exercise('merged', 'PR_ALREADY_MERGED');
  }
  @IsTest
  static void ready() {
    AIExecutionContext c = AIExecutionContext.load(
      AIRunService.state(AIGitPublicationTest.saved().run)
    );
    c.currentNode = 'pr';
    Map<String, Object> cfg = c.workflow.getNode('pr').config;
    cfg.put('draft', false);
    cfg.put('titleTemplate', 'Review {requirement}');
    cfg.put('descriptionTemplate', 'Run {run} fixes #42 @someone');
    AIGitPull.Request req = AIGitPull.describe(
      c,
      new AIGitPull.Result(),
      AIChangeSet.parse(AIGitPublicationTest.proposal()),
      System.now(),
      2,
      'marker',
      null
    );
    Assert.isFalse(req.draft);
    Assert.areEqual('Review Proposal', req.title);
    Assert.isFalse(req.body.contains('#42') || req.body.contains('@someone'));
    Assert.isTrue(req.body.contains('Revision 2'));
  }
  @IsTest
  static void disabled() {
    Id run = prepare();
    update new AI_Project__c(
      Id = AIGitPublicationTest.saved().snap.projectId,
      GitHub_Enabled__c = false
    );
    Assert.areEqual('Failed', AIGitPublicationTest.step(run));
  }
  @IsTest
  static void cancellation() {
    Id run = prepare();
    AI_Step_Run__c step = AIWorkflowDispatcher.attempt(
      AIRunService.state(run).Active_Execution_Key__c
    );
    AIWorkflowDispatcher.reconcile(run, null, null, null, true);
    Assert.areEqual(
      'Cancelled',
      AIRunService.executeClaim(
        run,
        step.Execution_Key__c,
        step.Execution_Token__c,
        run
      )
    );
  }
  @IsTest
  static void config() {
    try {
      AIRunController.pullStatus(null, null, true);
      Assert.fail('Expected denial');
    } catch (AuraHandledException expected) {
    }
    AI_Workflow__c w = AIWorkflowTest.draft();
    w.Definition_JSON__c = [
        SELECT Definition_JSON__c
        FROM AI_Workflow__c
        LIMIT 1
      ]
      .Definition_JSON__c.replace(
        '"sourceNodeId":"pub"',
        '"sourceNodeId":"dev"'
      );
    Assert.isFalse(AIWorkflowValidator.validate(w).isValid);
    Assert.areEqual('Withheld', AIGitPull.clean('github_pat_example', 100));
    Assert.areEqual(
      'Withheld',
      AIGitPull.clean('All automated tests passed', 100)
    );
    Assert.areEqual('user fixes 12', AIGitPull.clean('@user fixes #12', 100));
  }
}
