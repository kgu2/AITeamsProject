@IsTest
public class AICiTest {
  @TestSetup
  static void setup() {
    AIGitPublicationTest.setupWorkflow(true, 'DISPATCH_WORKFLOW');
  }
  public class Mock extends AIGitPublicationTest.Mock {
    public String mode = 'success', event = 'workflow_dispatch';
    public Integer posts = 0;
    private HttpRequest pullRequest() {
      HttpRequest req = new HttpRequest();
      req.setMethod('GET');
      req.setEndpoint('callout:GitHub/repos/org/demo/pulls/7');
      return req;
    }
    public override HttpResponse respond(HttpRequest req) {
      String path = req.getEndpoint();
      HttpResponse res = new HttpResponse();
      res.setStatusCode(200);
      String wf = '{"id":42,"name":"Tests","path":".github/workflows/test.yml","state":"active"}';
      if (path.contains('/check-runs/33/annotations'))
        res.setBody(
          '[{"path":"force-app/main/a.test.js","start_line":4,"annotation_level":"failure","title":"Unit","message":"Expected one card"},{"path":".github","start_line":9,"annotation_level":"failure","message":"Process completed with exit code 1."}]'
        );
      else if (mode == 'moved' && path.contains('/git/ref/heads/')) {
        res.setBody(
          '{"ref":"refs/heads/' +
            path.substringAfter('/heads/') +
            '","object":{"sha":"' +
            'f'.repeat(40) +
            '"}}'
        );
      } else if (mode == 'oversize' && path.contains('/jobs?')) {
        res.setHeader('Content-Length', '900000');
        res.setBody('{}');
      } else if (path.contains('/contents/.github/workflows/test.yml')) {
        Blob yaml = Blob.valueOf('on:\n  workflow_dispatch:\n');
        res.setBody(
          '{"path":".github/workflows/test.yml","sha":"' +
            'c'.repeat(40) +
            '","size":' +
            yaml.size() +
            ',"type":"file","encoding":"base64","content":"' +
            EncodingUtil.base64Encode(yaml) +
            '"}'
        );
      } else if (path.contains('/actions/workflows?'))
        res.setBody('{"total_count":1,"workflows":[' + wf + ']}');
      else if (path.endsWith('/actions/workflows/42'))
        res.setBody(wf);
      else if (path.endsWith('/dispatches')) {
        Assert.areEqual('POST', req.getMethod());
        posts++;
        Assert.isTrue(
          req.getBody().contains(AIGitPublicationTest.saved().branch)
        );
        Assert.isTrue(req.getBody().contains('return_run_details'));
        if (mode == 'timeout')
          throw new CalloutException('timeout');
        if (mode == 'empty') {
          res.setStatusCode(204);
          res.setBody('');
        } else
          res.setBody('{"workflow_run_id":700}');
      } else if (path.contains('/actions/')) {
        AIGitPublication.State s = AIGitPublicationTest.saved();
        Datetime stamp = System.now();
        String outcome = mode == 'queued' ? null : mode;
        String data = JSON.serialize(
          new Map<String, Object>{
            'id' => 700,
            'run_number' => 12,
            'run_attempt' => 1,
            'workflow_id' => 42,
            'repository' => new Map<String, Integer>{ 'id' => 14 },
            'head_repository' => new Map<String, Integer>{ 'id' => 14 },
            'head_branch' => s.branch,
            'head_sha' => s.revision,
            'event' => event,
            'pull_requests' => event == 'pull_request'
              ? JSON.deserializeUntyped(
                  '[' +
                    new AIGitPullTest.Mock().respond(pullRequest()).getBody() +
                    ']'
                )
              : null,
            'status' => mode == 'queued' ? 'queued' : 'completed',
            'conclusion' => outcome,
            'created_at' => stamp,
            'run_started_at' => stamp.addSeconds(-10),
            'updated_at' => stamp
          }
        );
        if (mode == 'rate') {
          res.setStatusCode(429);
          res.setHeader('Retry-After', '60');
          res.setBody('{}');
        } else if (path.contains('/runs?'))
          res.setBody(
            mode == 'missing'
              ? '{"total_count":0,"workflow_runs":[]}'
              : '{"total_count":1,"workflow_runs":[' + data + ']}'
          );
        else if (path.contains('/jobs?'))
          res.setBody(
            '{"total_count":1,"jobs":[{"id":33,"run_id":700,"run_attempt":1,"name":"Unit","status":"completed","conclusion":"' +
              mode +
              '","steps":[{"name":"Assertions","status":"completed","conclusion":"' +
              mode +
              '"}]}]}'
          );
        else if (path.contains('/artifacts?'))
          res.setBody(
            '{"total_count":1,"artifacts":[{"id":21,"name":"report","expired":false,"size_in_bytes":12}]}'
          );
        else if (path.endsWith('/runs/700') || path.endsWith('/runs/701'))
          res.setBody(data);
        else
          Assert.fail(path);
      } else
        return super.respond(req);
      return res;
    }
  }
  @future(callout=true)
  public static void startCI(Id q, Id project, String mode) {
    Test.setMock(HttpCalloutMock.class, new Mock());
    String version = (String) AIProjectGitHubService.load(project)
      .get('version');
    Assert.isTrue(
      AIProjectGitHubController.ciWorkflows(project, version)
        .contains('test.yml')
    );
    AIProjectGitHubController.configureCI(
      project,
      version,
      '{"workflowId":42,"mode":"' +
        mode +
        '","minutes":30,"intervalMinutes":1}',
      false
    );
    Id run = AIRunService.initialize(q);
    AIWorkflowDispatcher.simulate = true;
    AIWorkflowDispatcher.start(run);
    AIWorkflowDispatcher.claim(run, run);
    AIGitPublicationTest.step(run);
    AIWorkflowDispatcher.claim(run, run);
  }
  @future(callout=true)
  public static void advance(
    Id run,
    Boolean dispatch,
    String mode,
    Integer seconds
  ) {
    AIWorkflowDispatcher.simulate = true;
    AIWorkflowDispatcher.testTime = System.now().addSeconds(seconds);
    Mock api = new Mock();
    api.mode = mode;
    if (mode == 'missing')
      api.event = 'push';
    Test.setMock(HttpCalloutMock.class, api);
    String status = AIGitPublicationTest.step(run);
    Assert.areEqual(
      'In Progress',
      status,
      AIRunService.state(run).Error_Details__c ?? mode
    );
    if (dispatch)
      AIWorkflowDispatcher.claim(run, run);
    if (new Set<String>{ 'empty', 'timeout', 'details' }.contains(mode))
      Assert.areEqual(1, api.posts);
    else
      Assert.areEqual(0, api.posts);
  }
  @future(callout=true)
  static void recoverCI(Id run) {
    AIWorkflowDispatcher.simulate = true;
    AI_Step_Run__c previous = AIWorkflowDispatcher.attempt(
      AIRunService.state(run).Active_Execution_Key__c
    );
    AIWorkflowDispatcher.reconcile(
      run,
      previous.Execution_Key__c,
      previous.Execution_Token__c,
      run,
      false
    );
    Assert.areEqual(
      'WAITING_FOR_RUN',
      AIExecutionContext.load(AIRunService.state(run)).ci.phase
    );
    Assert.areNotEqual(
      previous.Execution_Token__c,
      AIWorkflowDispatcher.attempt(previous.Execution_Key__c).Execution_Token__c
    );
  }
  @IsTest
  static void lostResponse() {
    Assert.areEqual(
      700,
      complete(prepare('lost', null), 'workflow_dispatch', 'success', 85)
        .externalId
    );
  }
  @IsTest
  static void changed() {
    Assert.areEqual(
      'CI_BRANCH_CHANGED',
      complete(prepare('details', null), 'workflow_dispatch', 'moved', 80)
        .problem
    );
  }
  @IsTest
  static void oversized() {
    Assert.areEqual(
      'RESPONSE_TOO_LARGE',
      complete(prepare('details', null), 'workflow_dispatch', 'oversize', 80)
        .problem
    );
  }
  @IsTest
  static void refresh() {
    Id run = prepare('details', 'queued');
    AICiGate.Report saved = AIExecutionContext.load(AIRunService.state(run)).ci;
    Mock api = new Mock();
    Test.setMock(HttpCalloutMock.class, api);
    Assert.isTrue(
      AIRunController.testStatus(run, saved.stepId, true).contains('success')
    );
    Assert.areEqual(
      'queued',
      AIExecutionContext.load(AIRunService.state(run)).ci.externalStatus
    );
    Assert.areEqual(0, api.posts);
  }
  @IsTest
  static void outcomes() {
    AICiApi.RunData data = new AICiApi.RunData();
    data.status = 'completed';
    for (
      String conclusion : new List<String>{
        'success',
        'neutral',
        'cancelled',
        'timed_out',
        'failure',
        'skipped',
        'stale',
        'startup_failure',
        'action_required',
        'unexpected',
        null
      }
    ) {
      data.conclusion = conclusion;
      Assert.areEqual(conclusion == 'success', AICiGate.passed(data));
    }
    data.conclusion = 'success';
    data.status = 'waiting';
    Assert.isFalse(AICiGate.passed(data));
  }
  public static Id prepare(String mode, String intermediate) {
    AIGitPublication.State s = AIGitPublicationTest.saved();
    AIApprovalService.approve(s.approval, 'Approved');
    AIWorkflowDispatcher.claim(s.run, s.run);
    Test.startTest();
    advance(s.run, false, 'pub', 0);
    advance(s.run, false, 'pub', 0);
    advance(s.run, false, 'pub', 0);
    advance(s.run, false, 'pub', 0);
    advance(s.run, true, 'pub', 0);
    advance(s.run, false, mode == 'monitor' ? 'missing' : 'prepare', 0);
    if (mode == 'lost')
      recoverCI(s.run);
    else if (mode != 'monitor')
      advance(s.run, false, mode, 0);
    if (intermediate != null)
      advance(s.run, false, intermediate, 70);
    Test.stopTest();
    return s.run;
  }
  public static AICiGate.Report complete(
    Id run,
    String event,
    String mode,
    Integer seconds
  ) {
    AIWorkflowDispatcher.testTime = System.now().addSeconds(seconds);
    Mock api = new Mock();
    api.mode = mode;
    api.event = event;
    Test.setMock(HttpCalloutMock.class, api);
    AI_Step_Run__c step = AIWorkflowDispatcher.attempt(
      AIRunService.state(run).Active_Execution_Key__c
    );
    Assert.areEqual(
      'In Progress',
      AIRunService.executeClaim(run, step.Execution_Key__c, 'wrong', run)
    );
    String status = AIGitPublicationTest.step(run);
    Assert.areEqual(0, api.posts);
    AIExecutionContext ctx = AIExecutionContext.load(AIRunService.state(run));
    Assert.areEqual(
      mode == 'success' ? 'In Progress' : 'Failed',
      status,
      JSON.serialize(ctx.ci)
    );
    Assert.isNotNull(ctx.outputs.get('ci').versionId);
    AICiGate.Report result = (AICiGate.Report) JSON.deserialize(
      ctx.getOutput('ci'),
      AICiGate.Report.class
    );
    Assert.areEqual(result.stepId, step.Id);
    Assert.isTrue(
      AIRunController.testStatus(run, step.Id, false).contains('schemaVersion')
    );
    return result;
  }
  @IsTest
  static void byId() {
    Id run = prepare('details', 'queued');
    AICiGate.Report report = complete(run, 'workflow_dispatch', 'success', 150);
    Assert.areEqual(700, report.externalId);
    Assert.areEqual(1, report.artifacts.size());
    Assert.areEqual('Unit', report.jobs[0].name);
    AIWorkflowDispatcher.claim(run, run);
    Assert.areEqual('Completed', AIGitPublicationTest.step(run));
  }
  @IsTest
  static void ambiguousPost() {
    Id run = prepare('timeout', null);
    AICiGate.Report report = complete(run, 'workflow_dispatch', 'failure', 90);
    Assert.areEqual('CI_GATE_FAILED', report.problem);
    Assert.isTrue(report.failures.contains('Unit / Assertions'));
    Map<String, Object> build = AIBuildController.progress(run);
    Assert.areEqual('stopped', build.get('state'));
    Assert.isTrue(((List<String>) build.get('problems')).isEmpty());
  }
  @IsTest
  static void emptyResponse() {
    Assert.areEqual(
      'neutral',
      complete(prepare('empty', 'rate'), 'workflow_dispatch', 'neutral', 150)
        .conclusion
    );
  }
  @IsTest
  static void timedOut() {
    Assert.areEqual(
      'TIMED_OUT',
      complete(prepare('empty', null), 'workflow_dispatch', 'missing', 1900)
        .phase
    );
  }
  @IsTest
  static void cancelled() {
    Id run = prepare('details', null);
    AI_Step_Run__c step = AIWorkflowDispatcher.attempt(
      AIRunService.state(run).Active_Execution_Key__c
    );
    AICancellationService.cancel(run);
    Assert.isTrue(
      AIRunController.testStatus(run, step.Id, true).contains('CANCELLED')
    );
    try {
      AIRunController.testStatus(
        run,
        AIGitPublicationTest.saved().source,
        false
      );
      Assert.fail('wrong step');
    } catch (AuraHandledException expected) {
      Assert.isNotNull(expected.getMessage());
    }
  }
  @IsTest
  static void actionValidation() {
    AI_Workflow__c w = AIWorkflowTest.draft();
    String graph = [SELECT Definition_JSON__c FROM AI_Workflow__c LIMIT 1]
    .Definition_JSON__c;
    for (
      String bad : new List<String>{
        graph.replace('"mode":', '"minutes":31,"mode":'),
        graph.replace('"mode":', '"pullNodeId":"dev","mode":'),
        graph.replace('"mode":', '"inputs":{"custom":"bad"},"mode":'),
        graph.replace('"mode":', '"analyzeFailure":true,"mode":'),
        graph.replace('"sourceNodeId":"pub"', '"sourceNodeId":"review"')
      }
    ) {
      w.Definition_JSON__c = bad;
      Assert.isFalse(AIWorkflowValidator.validate(w).isValid, bad);
    }
  }
  @IsTest
  static void synthetic() {
    AICiGate.Report r = new AICiGate.Report();
    r.branch = 'feature';
    r.target = 'main';
    r.workflowId = 42;
    r.prNumber = 7;
    r.repositoryId = '14';
    r.event = 'pull_request';
    r.since = System.now().addMinutes(-1);
    r.deadline = System.now().addMinutes(1);
    r.parent = 'parent';
    r.published = 'published';
    r.mergeSha = 'synthetic';
    AICiApi.RunData item = (AICiApi.RunData) JSON.deserialize(
      '{"id":700,"run_attempt":1,"workflow_id":42,"event":"pull_request","head_repository":{"id":14},"repository":{"id":14},"head_branch":"feature","head_sha":"synthetic","pull_requests":[{"prNumber":7,"head":{"repo":{"id":14},"ref":"feature","sha":"published"},"base":{"repo":{"id":14},"ref":"main","sha":"parent"}}]}',
      AICiApi.RunData.class
    );
    item.created_at = System.now();
    Assert.isTrue(AICiGate.matches(r, item, false));
    r.earlierRuns.add(item.id);
    Assert.isFalse(AICiGate.matches(r, item, false));
    r.earlierRuns.clear();
    item.created_at = r.since.addSeconds(-1);
    Assert.isFalse(AICiGate.matches(r, item, false));
    item.created_at = System.now();
    item.head_sha = 'other';
    Assert.isFalse(AICiGate.matches(r, item, false));
    item.head_sha = 'published';
    AICiApi.Runs batch = new AICiApi.Runs();
    batch.total_count = 2;
    batch.workflow_runs = new List<AICiApi.RunData>{ item, item };
    try {
      AICiGate.discover(r, batch, false);
      Assert.fail('ambiguous');
    } catch (AIChangeSet.InvalidException e) {
      Assert.areEqual('CI_AMBIGUOUS_RUN', e.getMessage());
    }
    item.pull_requests[0].prNumber = 9;
    Assert.isFalse(AICiGate.matches(r, item, false));
  }
  private class PullMock implements HttpCalloutMock {
    String mergeCommit, head = 'published';
    public HttpResponse respond(HttpRequest req) {
      Assert.areEqual('GET', req.getMethod());
      HttpResponse res = new HttpResponse();
      res.setStatusCode(200);
      res.setBody(
        '{"number":7,"state":"open","merge_commit_sha":"' +
          mergeCommit +
          '","head":{"ref":"feature","sha":"' +
          head +
          '","repo":{"id":14}},"base":{"ref":"main","sha":"parent","repo":{"id":14}}}'
      );
      return res;
    }
  }
  private static String pullProblem(AICiGate.Report r) {
    try {
      AICiGate.livePull(r);
      return null;
    } catch (AIChangeSet.InvalidException e) {
      return e.getMessage();
    }
  }
  @IsTest
  static void mergeRefresh() {
    AICiGate.Report r = new AICiGate.Report();
    r.owner = 'org';
    r.repo = 'demo';
    r.repositoryId = '14';
    r.branch = 'feature';
    r.target = 'main';
    r.event = 'pull_request';
    r.prNumber = 7;
    r.published = 'published';
    r.parent = 'parent';
    PullMock api = new PullMock();
    Test.setMock(HttpCalloutMock.class, api);
    Test.startTest();
    // GitHub replaces the previous test merge asynchronously after a push.
    api.mergeCommit = 'stale';
    Assert.isNull(pullProblem(r));
    api.mergeCommit = 'current';
    Assert.isNull(pullProblem(r));
    Assert.areEqual('current', r.mergeSha);
    r.tested = 'published';
    api.mergeCommit = 'refreshed';
    Assert.isNull(pullProblem(r));
    // A result for the merge commit itself must still match the live merge.
    r.tested = 'refreshed';
    Assert.isNull(pullProblem(r));
    api.mergeCommit = 'replaced';
    Assert.areEqual('CI_MERGE_CHANGED', pullProblem(r));
    api.head = 'other';
    Assert.areEqual('CI_PR_CHANGED', pullProblem(r));
    Test.stopTest();
  }
  @IsTest
  static void separatePolicies() {
    AIGitPublication.State s = AIGitPublicationTest.saved();
    Id project = s.snap.projectId;
    // A value saved before Sprint 8 holds one policy without a purpose.
    AICiConfig.Policy old = new AICiConfig.Policy();
    old.mode = 'DISPATCH_WORKFLOW';
    old.correlation = true;
    old.minutes = 30;
    old.intervalMinutes = 1;
    old.workflowId = 7;
    old.owner = 'org';
    old.repo = 'demo';
    old.path = AIWorkspaceInspection.PATH;
    AICiConfig.pending = project;
    AICiConfig.body = JSON.serialize(old);
    update as system new AI_Project__c(
      Id = project,
      CI_Config__c = AICiConfig.body
    );
    AICiConfig.Settings saved = AICiConfig.settings(project);
    Assert.areEqual(7, saved.inspection.workflowId);
    Assert.isNull(saved.pullRequest);
    Assert.isTrue(AICiConfig.unchanged(project, old));

    AIWorkflowDefinition.Node ci = new AIWorkflowDefinition.Node();
    ci.config = new Map<String, Object>{ 'mode' => 'MONITOR_EXISTING_RUN' };
    Assert.areEqual(
      'CI_PULL_REQUEST_POLICY_REQUIRED',
      policyProblem(project, ci)
    );

    Test.startTest();
    Test.setMock(HttpCalloutMock.class, new Mock());
    String version = (String) AIProjectGitHubService.load(project)
      .get('version');
    String settings = '{"workflowId":42,"mode":"MONITOR_EXISTING_RUN","minutes":30,"intervalMinutes":1}';
    try {
      AICiConfig.save(project, version, settings, true);
      Assert.fail('A pull request workflow cannot inspect workspaces.');
    } catch (AIChangeSet.InvalidException e) {
      Assert.areEqual('CI_WORKFLOW_PURPOSE_MISMATCH', e.getMessage());
    }
    AIProjectGitHubController.configureCI(project, version, settings, false);
    Test.stopTest();

    saved = AICiConfig.settings(project);
    Assert.areEqual(42, saved.pullRequest.workflowId);
    Assert.areEqual(7, saved.inspection.workflowId);
    Assert.areEqual(42, AICiConfig.resolve(project, ci).workflowId);
    Assert.isTrue(AICiConfig.unchanged(project, old));

    AIProjectGitHubController.configureCI(
      project,
      (String) AIProjectGitHubService.load(project).get('version'),
      '{"mode":"DISABLED"}',
      true
    );
    Assert.isFalse(AICiConfig.unchanged(project, old));
    Assert.isTrue(AICiConfig.unchanged(project, saved.pullRequest));
    ci.config.put('inspect', true);
    Assert.areEqual(
      'CI_INSPECTION_POLICY_REQUIRED',
      policyProblem(project, ci)
    );
  }
  private static String policyProblem(
    Id project,
    AIWorkflowDefinition.Node node
  ) {
    try {
      AICiConfig.resolve(project, node);
      return null;
    } catch (AIChangeSet.InvalidException e) {
      return e.getMessage();
    }
  }
  @IsTest
  static void safeguards() {
    try {
      new AICiApi('org', 'demo').dispatch(new AIExecutionContext());
      Assert.fail('unauthorized');
    } catch (AIChangeSet.InvalidException e) {
      Assert.isNotNull(e.getMessage());
    }
    Assert.areEqual('Withheld', AICiGate.clean('github_pat_secret'));
    AIGitPublication.State s = AIGitPublicationTest.saved();
    String version = (String) AIProjectGitHubService.load(s.snap.projectId)
      .get('version');
    try {
      AIProjectGitHubController.configureCI(
        s.snap.projectId,
        version,
        '{"mode":"DISPATCH_WORKFLOW","minutes":99}',
        false
      );
      Assert.fail('invalid');
    } catch (AuraHandledException expected) {
      Assert.isNotNull(expected.getMessage());
    }
    AIProjectGitHubController.configureCI(
      s.snap.projectId,
      version,
      '{"mode":"DISABLED"}',
      false
    );
    Assert.isNull(AICiConfig.read(s.snap.projectId));
    try {
      AICiConfig.resolve(s.snap.projectId, new AIWorkflowDefinition.Node());
      Assert.fail('disabled');
    } catch (AIChangeSet.InvalidException e) {
      Assert.isNotNull(e.getMessage());
    }
  }
}
