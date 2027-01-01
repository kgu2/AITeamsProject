@IsTest
public class AIGitPublicationTest {
  static final String BASE = 'a'.repeat(40),
    TREE = 'b'.repeat(40),
    NEW_TREE = 'c'.repeat(40),
    REV = 'd'.repeat(40),
    OLD = 'e'.repeat(40);
  public static String proposal() {
    return '{"schemaVersion":"1","changeSetId":"demo","summary":"Example","tests":"Inspect","limitations":"None","commitMessage":"Update docs","files":[{"operation":"CREATE","path":"new.md","content":"new"},{"operation":"UPDATE","path":"edit.md","content":"updated","originalSha":"' +
      OLD +
      '"},{"operation":"DELETE","path":"remove.md","originalSha":"' +
      OLD +
      '"}]}';
  }
  public static String identity(Id approval) {
    String raw = [
      SELECT Git_State__c
      FROM AI_Approval__c
      WHERE Id = :approval
      WITH SYSTEM_MODE
    ]
    .Git_State__c;
    return raw == null
      ? null
      : ((AIGitPublication.State) JSON.deserialize(
            raw,
            AIGitPublication.State.class
          ))
          .identity;
  }
  // What GitHub reports after publishing the approved change set.
  public static String published(String scenario) {
    AIChangeSet approved = ((AIChangeSet.Artifact) JSON.deserialize(
        AIRemediation.file(saved().version),
        AIChangeSet.Artifact.class
      ))
      .proposal;
    List<Object> files = new List<Object>();
    for (AIChangeSet.Change f : approved.files)
      files.add(
        new Map<String, Object>{
          'filename' => f.path,
          'status' => f.operation == 'CREATE'
            ? 'added'
            : f.operation == 'UPDATE' ? 'modified' : 'removed',
          'sha' => f.operation == 'DELETE'
            ? OLD
            : AIPublicationGate.blobSha(
                scenario == 'content' ? 'altered' : f.content
              )
        }
      );
    if (scenario == 'extra')
      files.add(
        new Map<String, Object>{
          'filename' => 'qa/TC1.json',
          'status' => 'added',
          'sha' => OLD
        }
      );
    return JSON.serialize(files);
  }
  public virtual class Mock implements HttpCalloutMock {
    public String current, scenario, newTree = NEW_TREE;
    Integer patches = 0, commits = 0;
    public virtual HttpResponse respond(HttpRequest req) {
      String path = req.getEndpoint(), verb = req.getMethod();
      HttpResponse res = new HttpResponse();
      res.setStatusCode(verb == 'POST' ? 201 : 200);
      String body;
      if (path.startsWith('callout:OpenAI')) {
        Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(
          req.getBody()
        );
        if (req.getBody().contains('Review the proposal'))
          Assert.isFalse(payload.containsKey('text'));
        else if (payload.get('tool_choice') == 'required') {
          Assert.isFalse(payload.containsKey('text'));
          Assert.isTrue(req.getBody().contains('github_get_repository_tree'));
          res.setBody(
            '{"id":"read","model":"resolved","status":"completed","usage":{"input_tokens":10,"output_tokens":5,"total_tokens":15},"output":[{"type":"function_call","name":"github_get_repository_tree","call_id":"tree_read","arguments":"{}"}]}'
          );
          return res;
        } else {
          Assert.isTrue(req.getBody().contains('function_call_output'));
          Assert.isTrue(req.getBody().contains('edit.md'));
          Assert.isTrue(req.getBody().contains('"minItems":1'));
          Map<String, Object> fmt = (Map<String, Object>) ((Map<String, Object>) payload.get(
              'text'
            ))
            .get('format');
          Assert.areEqual('json_schema', fmt.get('type'));
          Assert.areEqual(true, fmt.get('strict'));
          Assert.areEqual('agentops_change_set_v1', fmt.get('name'));
          Assert.isTrue(payload.containsKey('tools'));
        }
        body =
          '{"id":"mock","model":"resolved","status":"completed","usage":{"input_tokens":10,"output_tokens":5,"total_tokens":15},"output":[{"type":"message","content":[{"type":"output_text","text":' +
          JSON.serialize(
            req.getBody().contains('Review the proposal')
              ? 'Reviewed'
              : req.getBody().contains('Clarify docs')
                  ? proposal().replace('updated', 'Revised documentation')
                  : proposal()
          ) +
          '}]}]}';
      } else if (path.endsWith('/repos/org/demo')) {
        body = '{"id":14,"full_name":"org/demo","default_branch":"main"}';
      } else if (path.endsWith('/branches/main')) {
        body =
          '{"name":"main","commit":{"sha":"' +
          (scenario == 'advanced' ? REV : BASE) +
          '","commit":{"tree":{"sha":"' +
          TREE +
          '"}}}}';
      } else if (path.contains('/git/trees/')) {
        body =
          '{"sha":"' +
          TREE +
          '","truncated":false,"tree":[{"path":"edit.md","type":"blob","mode":"100644","size":3,"sha":"' +
          OLD +
          '"},{"path":"remove.md","type":"blob","mode":"100644","size":3,"sha":"' +
          OLD +
          '"}]}';
      } else if (path.contains('/contents/')) {
        body =
          '{"type":"file","path":"' +
          path.substringAfter('/contents/').substringBefore('?') +
          '","size":3,"encoding":"base64","content":"b2xk","sha":"' +
          OLD +
          '"}';
      } else if (path.contains('/git/ref/heads/agentops/')) {
        String phase = saved().phase;
        if (phase == 'Build')
          current = scenario == 'unexpected' ? REV : BASE;
        if (phase == 'Publish')
          current = scenario == 'reconcile' ? REV : BASE;
        if (phase == 'Verify' || phase == 'Verified')
          current = REV;
        if (scenario == 'rate') {
          res.setStatusCode(429);
          body = '{}';
        } else if (current == null) {
          res.setStatusCode(404);
          body = '{}';
        } else
          body =
            '{"ref":"refs/heads/' +
            path.substringAfter('/heads/') +
            '","object":{"sha":"' +
            current +
            '"}}';
      } else if (path.endsWith('/git/refs')) {
        Assert.isNull(current);
        Assert.isTrue(req.getBody().contains(BASE));
        current = BASE;
        body =
          '{"ref":' +
          JSON.serialize(
            ((Map<String, Object>) JSON.deserializeUntyped(req.getBody()))
              .get('ref')
          ) +
          ',"object":{"sha":"' +
          BASE +
          '"}}';
      } else if (path.endsWith('/git/blobs')) {
        Map<String, Object> sent = (Map<String, Object>) JSON.deserializeUntyped(
          req.getBody()
        );
        Assert.areEqual('base64', sent.get('encoding'));
        body =
          '{"sha":"' +
          AIPublicationGate.blobSha(
            EncodingUtil.base64Decode((String) sent.get('content')).toString() +
            (scenario == 'blob' ? ' ' : '')
          ) +
          '"}';
      } else if (path.endsWith('/git/trees')) {
        Assert.isTrue(req.getBody().contains('"base_tree":"' + TREE + '"'));
        if (!req.getBody().contains('probe.js')) {
          Assert.isTrue(req.getBody().contains('"sha":null'));
          Assert.isTrue(req.getBody().contains('remove.md'));
        }
        Assert.isFalse(req.getBody().contains('qa/'));
        body = '{"sha":"' + newTree + '"}';
      } else if (path.endsWith('/git/commits')) {
        commits++;
        Assert.isTrue(req.getBody().contains('"parents":["' + BASE + '"]'));
        body = '{"sha":"' + REV + '"}';
      } else if (path.endsWith('/git/commits/' + REV)) {
        body =
          '{"sha":"' +
          REV +
          '","tree":{"sha":"' +
          newTree +
          '"},"parents":[{"sha":"' +
          BASE +
          '"}]}';
      } else if (path.contains('/git/refs/heads/agentops/')) {
        Assert.areNotEqual('reconcile', scenario);
        Assert.areEqual('PATCH', verb);
        Assert.isTrue(req.getBody().contains('"force":false'));
        Assert.isTrue(req.getBody().contains(REV));
        current = REV;
        patches++;
        if (scenario == 'timeout')
          throw new CalloutException('timeout');
        body = '{}';
      } else if (path.contains('/compare/')) {
        body = '{"ahead_by":1,"files":' + published(scenario) + '}';
      } else
        Assert.fail(path);
      res.setBody(body);
      return res;
    }
  }
  public static String step(Id run) {
    // These tests look at every saved phase, so each job does only one.
    AIToolLoop.workMillis = 0;
    AI_Step_Run__c claim = AIWorkflowDispatcher.attempt(
      AIRunService.state(run).Active_Execution_Key__c
    );
    return AIRunService.executeClaim(
      run,
      claim.Execution_Key__c,
      claim.Execution_Token__c,
      run
    );
  }
  @future(callout=true)
  private static void advanceCheckpoint(Id run) {
    if (run == null)
      run = [SELECT Id FROM AI_Run__c LIMIT 1].Id;
    AIWorkflowDispatcher.simulate = true;
    Test.setMock(HttpCalloutMock.class, new Mock());
    Assert.areEqual('In Progress', step(run));
  }
  @future(callout=true)
  private static void generate(Id run, Boolean last) {
    if (run == null)
      run = [SELECT Id FROM AI_Run__c LIMIT 1].Id;
    AIWorkflowDispatcher.simulate = true;
    Test.setMock(HttpCalloutMock.class, new Mock());
    Assert.areEqual('In Progress', step(run));
    AIWorkflowDispatcher.claim(run, run);
    if (last)
      Assert.areEqual('Waiting for Approval', step(run));
  }
  @TestSetup
  static void seed() {
    setupWorkflow(false);
  }
  public static void setupWorkflow(Boolean actions) {
    setupWorkflow(actions, null);
  }
  public static void setupWorkflow(Boolean actions, String ciMode) {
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
      for (String key : new List<String>{ 'qa', 'reviewer' })
        insert new AI_Agent__c(
          Name = key,
          Agent_Key__c = key,
          Provider__c = 'OpenAI',
          Is_Active__c = true,
          System_Prompt__c = 'Review the proposal'
        );
      AI_Workflow__c w = AIWorkflowTest.draft();
      w.Definition_JSON__c = '{"schemaVersion":1,"startNode":"start","nodes":[{"id":"start","type":"start","transitions":{"success":"dev"}},{"id":"dev","type":"agent","agentKey":"developer","transitions":{"success":"qa","failure":"failed"}},{"id":"qa","type":"agent","agentKey":"qa","transitions":{"success":"reviewer","failure":"failed"}},{"id":"reviewer","type":"agent","agentKey":"reviewer","transitions":{"success":"review","failure":"failed"}},{"id":"review","type":"approval","label":"Code review","config":{"assignment":"runInitiator","instructions":"Check code","allowRevision":true,"revisionTargetNodeId":"dev","changeSetSourceNodeId":"dev"},"transitions":{"approved":"done"}},{"id":"done","type":"end","outcome":"Completed"},{"id":"failed","type":"end","outcome":"Failed"}]}';
      if (actions)
        w.Definition_JSON__c = w.Definition_JSON__c.replace(
            '"approved":"done"',
            '"approved":"pub"'
          )
          .replace(
            '{"id":"done"',
            '{"id":"pub","type":"publishChanges","config":{"sourceNodeId":"review"},"transitions":{"success":"pr"}},{"id":"pr","type":"createPullRequest","config":{"sourceNodeId":"pub","contextNodeIds":["qa"]},"transitions":{"success":"done"}},{"id":"done"'
          );
      if (ciMode == 'fix') {
        ciMode = 'MONITOR_EXISTING_RUN';
        w.Max_Steps__c = 100;
        w.Definition_JSON__c = w.Definition_JSON__c.replace(
            '"success":"done"',
            '"success":"ci"'
          )
          .replace(
            '{"id":"done"',
            '{"id":"ci","type":"runAutomatedTests","config":{"sourceNodeId":"pub","pullNodeId":"pr","mode":"MONITOR_EXISTING_RUN","failurePolicy":"START_REMEDIATION","maxCorrections":3,"failedStep":"Assertions","analysisNodeId":"qa"},"transitions":{"success":"done"}},{"id":"done"'
          );
      } else if (ciMode != null) {
        w.Definition_JSON__c = w.Definition_JSON__c.replace(
            '"success":"pr"',
            '"success":"ci"'
          )
          .replace(
            '{"id":"pr","type":"createPullRequest","config":{"sourceNodeId":"pub","contextNodeIds":["qa"]}',
            '{"id":"ci","type":"runAutomatedTests","config":{"sourceNodeId":"pub","mode":"' +
              ciMode +
              '"}'
          );
      }
      insert w;
      Assert.isTrue(AIWorkflowService.publish(w.Id).isValid);
      AI_Project__c p = new AI_Project__c(
        Name = 'Demo',
        GitHub_Enabled__c = true,
        GitHub_Owner__c = 'org',
        GitHub_Repository__c = 'demo'
      );
      insert p;
      Test.startTest();
      Test.setMock(HttpCalloutMock.class, new Mock());
      Map<String, Object> checkedProject = AIProjectGitHubService.verify(
        p.Id,
        (String) AIProjectGitHubService.load(p.Id).get('version')
      );
      Assert.areEqual(
        'Connected',
        checkedProject.get('status'),
        JSON.serialize(checkedProject)
      );
      AI_Requirement__c q = new AI_Requirement__c(
        Name = 'Proposal',
        Description__c = 'Docs',
        Project__c = p.Id,
        Workflow__c = w.Id
      );
      insert q;
      Id run;
      if (ciMode != null) {
        AICiTest.startCI(q.Id, p.Id, ciMode);
      } else {
        run = AIRunService.initialize(q.Id);
        AIWorkflowDispatcher.simulate = true;
        AIWorkflowDispatcher.start(run);
        AIWorkflowDispatcher.claim(run, run);
        step(run);
        AIWorkflowDispatcher.claim(run, run);
      }
      advanceCheckpoint(run);
      advanceCheckpoint(run);
      advanceCheckpoint(run);
      generate(run, false);
      generate(run, false);
      generate(run, true);
      Test.stopTest();
    }
  }
  @IsTest
  static void approvalSource() {
    AIGitPublication.State s = saved();
    Assert.areEqual(
      'dev',
      [SELECT Node_Key__c FROM AI_Step_Run__c WHERE Id = :s.source].Node_Key__c
    );
    AI_Workflow__c w = AIWorkflowTest.draft();
    String graph = [SELECT Definition_JSON__c FROM AI_Workflow__c LIMIT 1]
    .Definition_JSON__c;
    w.Definition_JSON__c = graph;
    w.Max_Steps__c = 17;
    Assert.isFalse(AIWorkflowValidator.validate(w).isValid);
    w.Max_Steps__c = 18;
    Assert.isTrue(AIWorkflowValidator.validate(w).isValid);
    w.Definition_JSON__c = graph.replace(
      '"changeSetSourceNodeId":"dev"',
      '"changeSetSourceNodeId":"qa"'
    );
    Assert.isFalse(AIWorkflowValidator.validate(w).isValid);
    w.Definition_JSON__c = graph.replace(
      '"success":"qa","failure":"failed"',
      '"success":"qa","failure":"reviewer"'
    );
    Assert.isFalse(AIWorkflowValidator.validate(w).isValid);
    w.Definition_JSON__c = graph.replace(
      '"allowRevision":true,"revisionTargetNodeId":"dev",',
      ''
    );
    Assert.isTrue(AIWorkflowValidator.validate(w).isValid);
  }
  private static AI_Approval__c gate() {
    AIWorkflowDispatcher.simulate = true;
    return [
      SELECT Id, Run__c, Git_State__c
      FROM AI_Approval__c
      WITH SYSTEM_MODE
      ORDER BY Step_Run__r.Sequence__c DESC
      LIMIT 1
    ];
  }
  public static AIGitPublication.State saved() {
    return (AIGitPublication.State) JSON.deserialize(
      gate().Git_State__c,
      AIGitPublication.State.class
    );
  }
  private static Id approve() {
    AI_Approval__c row = gate();
    AIApprovalService.approve(row.Id, 'Reviewed');
    AIWorkflowDispatcher.claim(row.Run__c, row.Run__c);
    Assert.areEqual('Completed', step(row.Run__c));
    return row.Id;
  }
  private static void denied(Id key) {
    try {
      AIGitPublication.start(key, false);
      Assert.fail('Expected denial');
    } catch (AIChangeSet.InvalidException expected) {
    }
  }
  @IsTest
  static void pendingAndRejected() {
    AI_Approval__c row = gate();
    Assert.isTrue(AIApprovalController.publication(row.Id).contains('edit.md'));
    denied(row.Id);
    AIApprovalService.reject(row.Id, 'Unsafe');
    denied(row.Id);
  }
  @IsTest
  static void superseded() {
    AI_Approval__c row = gate();
    AIApprovalService.requestChanges(row.Id, 'Revise');
    denied(row.Id);
  }
  @IsTest
  static void reviseDeveloperThroughReviewers() {
    AIGitPublication.State original = saved();
    AIWorkflowDispatcher.simulate = true;
    AIExecutionContext initial = AIExecutionContext.load(
      AIRunService.state(original.run)
    );
    Id priorQA = initial.outputs.get('qa').stepId;
    String qaTrace = (String) AIRunMonitoringService.inspect(
        original.run,
        priorQA
      )
      .get('toolTrace');
    Assert.isTrue(qaTrace.contains(String.valueOf(original.version)));
    Assert.isTrue(qaTrace.contains(original.digest));
    String producerTrace = (String) AIRunMonitoringService.inspect(
        original.run,
        original.source
      )
      .get('toolTrace');
    Assert.isTrue(producerTrace.contains(String.valueOf(original.version)));
    Assert.isTrue(producerTrace.contains('"generated"'));
    Assert.areEqual(BASE, initial.repository.commitSha);
    Assert.areEqual(OLD, initial.repository.instructionBlobSha);
    Assert.areEqual(
      original.version,
      initial.outputs.get('qa').reviewed.get('dev')
    );
    Assert.areEqual(
      original.version,
      initial.outputs.get('reviewer').reviewed.get('dev')
    );
    AIApprovalService.requestChanges(original.approval, 'Clarify docs');
    Assert.areEqual(
      true,
      AIRunMonitoringService.inspect(original.run, priorQA).get('superseded')
    );
    AIExecutionContext c = AIExecutionContext.load(
      AIRunService.state(original.run)
    );
    Assert.areEqual('dev', c.currentNode);
    Assert.areEqual(original.version, c.revision.prior.versionId);
    Assert.isFalse(
      c.outputs.containsKey('dev') ||
        c.outputs.containsKey('qa') ||
        c.outputs.containsKey('reviewer')
    );
    AIWorkflowDispatcher.claim(original.run, original.run);
    Test.startTest();
    // Reuse the original SHA and initialize guidance for this revision.
    advanceCheckpoint(original.run);
    advanceCheckpoint(original.run);
    advanceCheckpoint(original.run);
    generate(original.run, false);
    generate(original.run, false);
    generate(original.run, true);
    Test.stopTest();
    AI_Approval__c fresh = [
      SELECT Id, Git_State__c, Step_Run__c
      FROM AI_Approval__c
      WHERE Status__c = 'Pending' AND Run__c = :original.run
      WITH SYSTEM_MODE
    ];
    AIGitPublication.State revised = (AIGitPublication.State) JSON.deserialize(
      fresh.Git_State__c,
      AIGitPublication.State.class
    );
    Assert.areNotEqual(original.approval, revised.approval);
    Assert.areNotEqual(original.version, revised.version);
    Assert.areNotEqual(original.digest, revised.digest);
    AIExecutionContext afterRevision = AIExecutionContext.load(
      AIRunService.state(original.run)
    );
    Assert.areEqual(
      revised.version,
      afterRevision.outputs.get('qa').reviewed.get('dev')
    );
    Assert.areEqual(
      revised.version,
      afterRevision.outputs.get('reviewer').reviewed.get('dev')
    );
    Assert.areNotEqual(priorQA, afterRevision.outputs.get('qa').stepId);
    Assert.areEqual(original.snap.commitSha, revised.snap.commitSha);
    Assert.areEqual(original.snap.initializedAt, revised.snap.initializedAt);
    Assert.areEqual(
      original.snap.instructionBlobSha,
      revised.snap.instructionBlobSha
    );
    Assert.areEqual(null, revised.reviewer);
    AIApprovalReview dto = AIApprovalController.review(fresh.Step_Run__c);
    Assert.areEqual(1, dto.revisionNumber);
    Assert.areEqual(3, dto.sources.size());
    Assert.areEqual(revised.source, dto.targetStepId);
    for (AI_Step_Run__c attempt : dto.sources)
      Assert.isTrue(attempt.Sequence__c > 5);
    denied(original.approval);
    denied(revised.approval);
  }
  @IsTest
  static void replaced() {
    Id key = approve();
    Id version = saved().version;
    Id doc = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :version]
    .ContentDocumentId;
    insert new ContentVersion(
      ContentDocumentId = doc,
      Title = 'Different',
      PathOnClient = 'changed.txt',
      VersionData = Blob.valueOf('changed')
    );
    denied(key);
  }
  @IsTest
  static void cancelled() {
    Id key = approve();
    AIGitPublication.start(key, true);
    denied(key);
  }
  @IsTest
  static void projectChanged() {
    Id key = approve();
    update new AI_Project__c(
      Id = saved().snap.projectId,
      GitHub_Enabled__c = false
    );
    denied(key);
  }
  @IsTest
  static void treeConflicts() {
    Test.setMock(HttpCalloutMock.class, new Mock());
    AIToolLoop.Snapshot snap = saved().snap;
    for (
      String raw : new List<String>{
        proposal()
          .replace('new.md', 'remove.md')
          .replace(
            '"path":"remove.md","originalSha"',
            '"path":"gone.md","originalSha"'
          ),
        proposal().replace('edit.md', 'absent.md'),
        proposal().replace('remove.md', 'missing.md'),
        proposal().replace(OLD, REV)
      }
    ) {
      Boolean blocked = false;
      try {
        AIChangeSet.parse(raw).capture(snap);
      } catch (AIChangeSet.InvalidException expected) {
        blocked = true;
      }
      Assert.isTrue(blocked);
    }
  }
  @IsTest
  static void protectedBinding() {
    AI_Approval__c row = gate();
    approve();
    AI_Approval__c closed = new AI_Approval__c(
      Id = row.Id,
      Comments__c = 'Changed'
    );
    Assert.isFalse(
      Database.update(closed, false, AccessLevel.SYSTEM_MODE).isSuccess()
    );
    row.Git_State__c = '{}';
    Assert.isFalse(
      Database.update(row, false, AccessLevel.SYSTEM_MODE).isSuccess()
    );
  }
  private static AIGitPublication.State exercise(String scenario) {
    Id key = approve();
    Mock mock = new Mock();
    mock.scenario = scenario;
    if (scenario == 'exists')
      mock.current = BASE;
    Test.setMock(HttpCalloutMock.class, mock);
    Test.startTest();
    AIGitPublication.start(key, false);
    denied(key);
    Id stale = saved().job;
    Test.stopTest();
    new AIGitPublication(key).runJob(stale);
    return saved();
  }
  @IsTest
  static void publish() {
    AIGitPublication.State s = exercise('success');
    Assert.areEqual('Verified', s.phase, JSON.serialize(s));
    Assert.areEqual(REV, s.revision);
    denied(s.approval);
    AIPublicationGate.Outcome result = (AIPublicationGate.Outcome) JSON.deserialize(
      AIRemediation.file(s.resultVersion),
      AIPublicationGate.Outcome.class
    );
    Assert.areEqual('Published', result.status);
    Assert.areEqual(s.digest, result.changeSetHash);
    Assert.areEqual(3, result.integrity.size());
    // This workflow has no validation, QA or structured review step.
    Assert.isTrue(AIPublicationGate.describe(s).isEmpty());
  }
  @IsTest
  static void concurrentRequests() {
    Id key = approve();
    Test.setMock(HttpCalloutMock.class, new Mock());
    Test.startTest();
    AIApprovalController.publishChanges(key, false);
    Id first = saved().job;
    try {
      AIApprovalController.publishChanges(key, false);
      Assert.fail();
    } catch (AuraHandledException e) {
      Assert.isTrue(e.getMessage().contains('JOB_ACTIVE'), e.getMessage());
    }
    Assert.areEqual(first, saved().job);
  }
  @IsTest
  static void unauthorizedUsers() {
    AIGitPublication.State s = saved();
    AI_Approval__c row = [SELECT Id, Step_Run__c FROM AI_Approval__c];
    User other = new User(
      ProfileId = UserInfo.getProfileId(),
      Username = UserInfo.getOrganizationId() + '.publisher@example.com',
      Alias = 'publish',
      LastName = 'Publisher',
      Email = 'publisher@example.com',
      TimeZoneSidKey = 'America/New_York',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
    System.runAs(other) {
      try {
        AIApprovalController.decide(
          row.Step_Run__c,
          row.Id,
          'approve',
          null,
          null,
          s.identity
        );
        Assert.fail();
      } catch (AuraHandledException expected) {
        Assert.isNotNull(expected.getMessage());
      }
    }
    Assert.areEqual('Validated', saved().phase);
    Id key = approve();
    System.runAs(other) {
      try {
        AIGitPublication.start(key, false);
        Assert.fail();
      } catch (AIChangeSet.InvalidException expected) {
        Assert.areEqual('PUBLICATION_CLOSED', expected.getMessage());
      }
    }
    Assert.areEqual('Approved', saved().phase);
  }
  @IsTest
  static void timeout() {
    Assert.areEqual('TIMEOUT', exercise('timeout').error);
  }
  @IsTest
  static void reconcile() {
    Assert.areEqual('Verified', exercise('reconcile').phase);
  }
  @IsTest
  static void unexpectedHead() {
    Assert.areEqual('UNEXPECTED_BRANCH_HEAD', exercise('unexpected').error);
  }
  @IsTest
  static void conflicts() {
    Assert.areEqual('BRANCH_EXISTS_START_NEW_RUN', exercise('exists').error);
  }
  @IsTest
  static void advanced() {
    AIGitPublication.State original = saved();
    AIGitPublication.State blocked = exercise('advanced');
    Assert.areEqual('BASE_ADVANCED_REFRESH_PROPOSAL', blocked.error);
    Assert.isTrue(
      AIGitPublication.review(blocked.approval).contains('Start a new run')
    );
    Assert.areEqual(original.version, blocked.version);
    Assert.areEqual(original.digest, blocked.digest);
    Assert.isNull(blocked.revision);
    Assert.areEqual(BASE, blocked.snap.commitSha);
  }
  @IsTest
  static void rate() {
    Assert.areEqual('RATE_LIMITED', exercise('rate').error);
  }
}
