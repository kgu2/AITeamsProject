@IsTest
public class AIWorkspaceInspectionTest {
  private static final String SPEC =
    '{"schemaVersion":1,"startNode":"start","nodes":[' +
    '{"id":"start","type":"start","transitions":{"success":"dev"}},' +
    '{"id":"dev","type":"agent","agentKey":"developer","transitions":{"success":"inspect","failure":"failed"}},' +
    '{"id":"inspect","type":"runAutomatedTests","label":"Test proposed code","config":{"inspect":true,"changeSetSourceNodeId":"dev","mode":"DISPATCH_WORKFLOW","correlation":true,CHECKS},"transitions":{"success":"done"}},' +
    '{"id":"done","type":"end","outcome":"Completed"},{"id":"failed","type":"end","outcome":"Failed"}]}';
  public virtual class Mock extends AIGitPublicationTest.Mock {
    public String mode, candidate;
    public AICiGate.Report report;
    public Integer posts = 0;
    public virtual override HttpResponse respond(HttpRequest req) {
      String path = req.getEndpoint();
      HttpResponse res = new HttpResponse();
      res.setStatusCode(200);
      if (path.contains('/contents/.github/workflows/')) {
        Blob source = Blob.valueOf(
          'run-name: ${{ inputs.agentops_execution }}\non:\n  workflow_dispatch:\n    inputs:\n      agentops_execution:\n        type: string'
        );
        res.setBody(
          '{"path":"' +
            AIWorkspaceInspection.PATH +
            '","sha":"' +
            'c'.repeat(40) +
            '","size":' +
            source.size() +
            ',"type":"file","encoding":"base64","content":"' +
            EncodingUtil.base64Encode(source) +
            '"}'
        );
      } else if (path.endsWith('/workflows/42')) {
        res.setBody(
          '{"id":42,"name":"Inspect","path":"' +
            AIWorkspaceInspection.PATH +
            '","state":"active"}'
        );
      } else if (path.endsWith('/dispatches')) {
        posts++;
        Assert.areEqual('POST', req.getMethod());
        Assert.isTrue(req.getBody().contains(report.correlation));
        Assert.isTrue(req.getBody().contains(String.valueOf(report.runId)));
        Assert.isTrue(req.getBody().contains(report.published));
        AICiApi.Dispatch payload = (AICiApi.Dispatch) JSON.deserialize(
          req.getBody(),
          AICiApi.Dispatch.class
        );
        if (report.plan != null) {
          Assert.isFalse(payload.inputs.containsKey('artifact'));
          Map<String, Object> input = (Map<String, Object>) JSON.deserializeUntyped(
            payload.inputs.get('validation')
          );
          Assert.areEqual(
            report.plan.implementationHash,
            AIChangeSet.hash(
              EncodingUtil.base64Decode((String) input.get('patch')).toString()
            )
          );
        } else {
          Assert.areEqual(
            String.valueOf(report.artifactVersion),
            payload.inputs.get('source_version')
          );
          String raw = EncodingUtil.base64Decode(payload.inputs.get('artifact'))
            .toString();
          Assert.areEqual(report.sourceHash, AIChangeSet.hash(raw));
          Assert.areEqual(report.sourceHash, payload.inputs.get('source_hash'));
        }
        res.setStatusCode(204);
        res.setBody('');
      } else if (
        path.contains('/runs?') ||
        path.endsWith('/runs/700') ||
        path.endsWith('/runs/702')
      ) {
        AICiApi.RunData data = new AICiApi.RunData();
        data.id = report.plan == null ? 700 : 702;
        data.workflow_id = 42;
        data.repository = new AIGitHubService.Repository();
        data.repository.id = 14;
        data.head_repository = data.repository;
        data.head_branch = 'main';
        data.head_sha = report.published;
        data.display_title = report.correlation;
        data.created_at = report.since.addSeconds(1);
        data.run_attempt = 1;
        data.event = 'workflow_dispatch';
        data.status = mode == 'queued' ||
          mode == 'in_progress'
          ? mode
          : 'completed';
        if (data.status == 'completed')
          data.conclusion = mode == 'failure' ? 'failure' : 'success';
        String correct = JSON.serialize(data);
        data.id = 701;
        data.display_title += '-other';
        res.setBody(
          path.contains('/runs?')
            ? '{"total_count":2,"workflow_runs":[' +
              JSON.serialize(data) +
              ',' +
              correct +
              ']}'
            : correct
        );
      } else if (path.contains('/jobs?'))
        res.setBody('{"total_count":0,"jobs":[]}');
      else if (path.contains('/artifacts?'))
        res.setBody(
          '{"total_count":1,"artifacts":[{"id":21,"name":"agentops-result-' +
            (report.plan == null ? '700' : '702') +
            '","expired":false,"size_in_bytes":400}]}'
        );
      else if (path.endsWith('/artifacts/21/zip')) {
        res.setStatusCode(302);
        res.setHeader('Location', 'https://example.blob.core.windows.net/mock');
        res.setBody('');
      } else if (path.endsWith('/mock')) {
        Assert.isNull(req.getHeader('Authorization'));
        AIWorkspaceInspection.Result result = new AIWorkspaceInspection.Result();
        result.runId = String.valueOf(report.runId);
        result.correlation = report.correlation;
        result.workflowRunId = '700';
        result.repository = 'org/demo';
        result.requestedRef = 'main';
        result.checkedOutSha = mode == 'mismatch'
          ? 'f'.repeat(40)
          : report.published;
        result.status = mode == 'failure' ? 'failure' : 'success';
        result.errorCode = mode == 'failure' ? 'INSPECTION_FAILED' : '';
        result.startedAt = report.since.addSeconds(1);
        result.completedAt = report.since.addSeconds(2);
        Compression.ZipWriter writer = new Compression.ZipWriter();
        if (report.plan != null) {
          result.workflowRunId = '702';
          result.startedAt = report.since.addSeconds(1);
          result.completedAt = report.since.addSeconds(2);
          AIWorkspaceValidation.Evidence v = new AIWorkspaceValidation.Evidence();
          result.validation = v;
          v.versionId = String.valueOf(report.plan.versionId);
          v.stepId = String.valueOf(report.stepId);
          v.implementationHash = mode == 'wrongHash'
            ? 'f'.repeat(64)
            : report.plan.implementationHash;
          v.treeSha = report.plan.treeSha;
          v.repositoryId = report.repositoryId;
          v.baseCommit = report.published;
          v.operations = new List<AIWorkspaceValidation.Operation>();
          for (String key : report.plan.operations) {
            AIWorkspaceValidation.Operation op = new AIWorkspaceValidation.Operation();
            op.operation = key;
            op.exitCode = 0;
            op.durationMs = 50;
            op.stdout = 'checked';
            op.stderr = '';
            op.truncated = false;
            op.status = 'passed';
            if (key == 'unit' && (mode == 'failure' || mode == 'falsePass')) {
              op.exitCode = 1;
              op.stderr = 'probe.js: unexpected value';
              op.status = 'failed';
              if (mode == 'failure')
                result.errorCode = 'VALIDATION_FAILED';
            }
            v.operations.add(op);
          }
        } else {
          result.sourceVersion = String.valueOf(report.artifactVersion);
          result.sourceHash = mode == 'badSource'
            ? '0'.repeat(64)
            : report.sourceHash;
          result.baseCommit = report.published;
          result.repositoryId = report.repositoryId;
        }
        if (report.plan == null && mode != 'failure') {
          result.treeSha = 'c'.repeat(40);
          String patch = '';
          result.files = new List<AIWorkspaceInspection.ChangedFile>();
          for (
            AIChangeSet.Change change : AIChangeSet.parse(
                candidate ?? AIGitPublicationTest.proposal()
              )
              .files
          ) {
            AIWorkspaceInspection.ChangedFile item = new AIWorkspaceInspection.ChangedFile();
            item.operation = change.operation;
            item.path = change.path;
            result.files.add(item);
            patch += 'diff --git a/' + item.path + ' b/' + item.path + '\n';
          }
          if (candidate != null)
            patch += '+' + AIChangeSet.parse(candidate).files[0].content + '\n';
          result.implementationHash = mode == 'badPatch'
            ? '0'.repeat(64)
            : AIChangeSet.hash(patch);
          writer.addEntry('implementation.patch', Blob.valueOf(patch));
          writer.addEntry('changes.diff', Blob.valueOf(patch));
          writer.addEntry(
            'manifest.json',
            Blob.valueOf(
              mode == 'badManifest' ? '[]' : JSON.serialize(result.files)
            )
          );
        }
        writer.addEntry('result.json', Blob.valueOf(JSON.serialize(result)));
        res.setBodyAsBlob(writer.getArchive());
      } else
        res = super.respond(req);
      return res;
    }
  }
  public static final String CHECKS = '"validation":"syntax,unit","repairs":0';
  @TestSetup
  static void setup() {
    seed(CHECKS);
  }
  // Every test starts with a finished proposal that waits for its checks.
  public static void seed(String checks) {
    AIWorkflowTest.grant();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert new AI_Agent__c(
        Name = 'Dev',
        Agent_Key__c = 'developer',
        Agent_Role__c = 'Developer',
        Provider__c = 'OpenAI',
        Is_Active__c = true,
        System_Prompt__c = 'Propose changes',
        Output_Format__c = 'GitHub Change Set',
        Tool_Configuration__c = '["github_read_file","github_get_repository_tree"]'
      );
      AI_Workflow__c w = AIWorkflowTest.draft();
      w.Definition_JSON__c = SPEC.replace('CHECKS', checks);
      begin(w, null);
      developer(false);
      developer(false);
      developer(false);
      developer(true);
      Test.stopTest();
    }
  }
  // Publish and launch. The caller flushes the asynchronous steps.
  public static void begin(AI_Workflow__c w, String criteria) {
    insert w;
    AIWorkflowValidator.Result reviewed = AIWorkflowService.publish(w.Id);
    Assert.isTrue(reviewed.isValid, JSON.serialize(reviewed));
    AI_Project__c p = new AI_Project__c(
      Name = 'Demo',
      GitHub_Enabled__c = true,
      GitHub_Owner__c = 'org',
      GitHub_Repository__c = 'demo'
    );
    insert p;
    Test.startTest();
    Test.setMock(HttpCalloutMock.class, new Mock());
    AIProjectGitHubService.verify(
      p.Id,
      (String) AIProjectGitHubService.load(p.Id).get('version')
    );
    AI_Requirement__c q = new AI_Requirement__c(
      Name = 'Inspect',
      Description__c = 'Inspect',
      Acceptance_Criteria__c = criteria,
      Project__c = p.Id,
      Workflow__c = w.Id
    );
    insert q;
    launch(q.Id, p.Id);
  }
  @future(callout=true)
  static void launch(Id q, Id project) {
    Test.setMock(HttpCalloutMock.class, new Mock());
    AIProjectGitHubController.configureCI(
      project,
      (String) AIProjectGitHubService.load(project).get('version'),
      '{"workflowId":42,"mode":"DISPATCH_WORKFLOW","minutes":30,"intervalMinutes":1,"correlation":true}',
      true
    );
    Id run = AIRunService.initialize(q);
    AIWorkflowDispatcher.simulate = true;
    AIWorkflowDispatcher.start(run);
    AIWorkflowDispatcher.claim(run, run);
    AIGitPublicationTest.step(run);
    AIWorkflowDispatcher.claim(run, run);
  }
  @future(callout=true)
  public static void developer(Boolean last) {
    Id run = [SELECT Id FROM AI_Run__c LIMIT 1].Id;
    AIWorkflowDispatcher.simulate = true;
    Test.setMock(HttpCalloutMock.class, new Mock());
    Assert.areEqual('In Progress', AIGitPublicationTest.step(run));
    if (last)
      AIWorkflowDispatcher.claim(run, run);
  }
  @future(callout=true)
  public static void advance(Id run, String mode, Integer seconds) {
    AIWorkflowDispatcher.simulate = true;
    AIWorkflowDispatcher.testTime = System.now().addSeconds(seconds);
    Mock api = new Mock();
    AIExecutionContext context = AIExecutionContext.load(
      AIRunService.state(run)
    );
    api.report = context.ci;
    api.mode = mode;
    Test.setMock(HttpCalloutMock.class, api);
    AIGitPublicationTest.step(run);
    Assert.areEqual(mode == 'dispatch' ? 1 : 0, api.posts);
    if (
      mode == 'failure' &&
      AIRunService.state(run).Current_Node_Key__c == 'dev'
    )
      AIWorkflowDispatcher.claim(run, run);
    if (mode == 'queued' || mode == 'in_progress')
      Assert.areEqual(
        mode,
        AIExecutionContext.load(AIRunService.state(run)).ci.externalStatus
      );
  }
  public static AICiGate.Report exercise(String mode) {
    Id run = [SELECT Id FROM AI_Run__c LIMIT 1].Id;
    Test.startTest();
    advance(run, 'prepare', 0);
    advance(run, 'dispatch', 0);
    advance(run, 'queued', 70);
    advance(run, 'in_progress', 140);
    advance(run, mode, mode == 'timeout' ? 1900 : 210);
    Test.stopTest();
    AIExecutionContext c = AIExecutionContext.load(AIRunService.state(run));
    Assert.isNotNull(c.outputs.get('inspect')?.versionId, JSON.serialize(c.ci));
    return (AICiGate.Report) JSON.deserialize(
      c.getOutput('inspect'),
      AICiGate.Report.class
    );
  }
  @IsTest
  static void failure() {
    Assert.areEqual(
      'INSPECTION_FAILED',
      exercise('failure').execution.errorCode
    );
  }
  @IsTest
  static void mismatch() {
    Assert.areEqual('CI_RESULT_SHA_MISMATCH', exercise('mismatch').problem);
  }
  @IsTest
  static void timeout() {
    Assert.areEqual('CI_TIMEOUT', exercise('timeout').problem);
  }
  @IsTest
  static void invalid() {
    Map<String, Object> changes = new Map<String, Object>{
      'command' => 'invalid',
      'mode' => 'MONITOR_EXISTING_RUN',
      'correlation' => false,
      'changeSetSourceNodeId' => 'start'
    };
    for (String key : changes.keySet()) {
      AIWorkflowDefinition d = AIWorkflowParser.parse(
        SPEC.replace('CHECKS', CHECKS)
      );
      AIWorkflowDefinition.Node n = d.getNode('inspect');
      Assert.areEqual(new List<String>{ 'dev' }, AICiConfig.sources(d, n));
      n.config.put(key, changes.get(key));
      try {
        AICiConfig.sources(d, n);
        Assert.fail('Accepted ' + key);
      } catch (AIChangeSet.InvalidException ex) {
        Assert.areEqual('PRECHECK_POLICY', ex.getMessage());
      }
    }
  }
}
