@IsTest
private class AIPublicationGateTest {
  private static final String BASE = 'a'.repeat(40), REV = 'd'.repeat(40);
  // The feedback workflow, followed by publication and a pull request.
  private static String graph() {
    return AIFeedbackTest.GRAPH.replace(
        '"approved":"done"',
        '"approved":"publish"'
      )
      .replace(
        '{"id":"done"',
        '{"id":"publish","type":"publishChanges","config":{"sourceNodeId":"approve"},"transitions":{"success":"pull"}},' +
        '{"id":"pull","type":"createPullRequest","config":{"sourceNodeId":"publish"},"transitions":{"success":"done"}},{"id":"done"'
      );
  }
  // Every test starts with a complete run waiting for final approval.
  @TestSetup
  static void setup() {
    AIFeedbackTest.seed(graph(), new List<String>{ 'success', 'minor' });
  }
  private static AIGitPublication.State saved() {
    return AIGitPublicationTest.saved();
  }
  private static AI_Approval__c gate() {
    AIWorkflowDispatcher.simulate = true;
    return [
      SELECT Id, Step_Run__c, Status__c, Run__c
      FROM AI_Approval__c
      WHERE Step_Run__r.Node_Key__c = 'approve'
    ];
  }
  private static AIExecutionContext load() {
    return AIExecutionContext.load(AIRunService.state(saved().run));
  }
  private static void approve(String identity) {
    AI_Approval__c row = gate();
    AIApprovalController.decide(
      row.Step_Run__c,
      row.Id,
      'approve',
      'Checked',
      null,
      identity
    );
    AIWorkflowDispatcher.claim(row.Run__c, row.Run__c);
  }
  // One execution of the current step. Records what reached GitHub.
  @future(callout=true)
  private static void go(String scenario, String expected) {
    AIWorkflowDispatcher.simulate = true;
    Id run = saved().run;
    Api mock = new Api();
    mock.scenario = scenario;
    mock.mode = scenario;
    mock.verified = true;
    if (scenario == 'resume')
      mock.current = BASE;
    if (scenario == 'foreign')
      mock.current = REV;
    if (scenario == 'tree')
      mock.newTree = 'f'.repeat(40);
    Test.setMock(HttpCalloutMock.class, mock);
    String actual = AIGitPublicationTest.step(run);
    AI_Run__c row = AIRunService.state(run);
    List<String> parts = expected.split(':');
    Assert.areEqual(
      parts[0],
      actual,
      scenario + ' ' + row.Current_Node_Key__c + ' ' + row.Error_Details__c
    );
    if (parts.size() > 1)
      Assert.areEqual(parts[1], row.Error_Details__c);
    if (new Set<String>{ 'tree', 'blob' }.contains(scenario))
      Assert.isFalse(mock.log.contains('commits'), 'Commit after a mismatch');
    if (new Set<String>{ 'advanced', 'foreign' }.contains(scenario))
      Assert.isTrue(mock.log.isEmpty(), String.join(mock.log, ','));
    if (scenario == 'resume')
      Assert.isFalse(mock.log.contains('refs'), 'Duplicate branch request');
    if (mock.description != null)
      described(mock.description);
    // Prepare the next execution. Callouts need a transaction without earlier DML.
    if (row.Next_Execution_At__c != null) {
      AIWorkflowDispatcher.testTime = row.Next_Execution_At__c.addMinutes(1);
      AIWorkflowDispatcher.reconcile(run, null, null, null, false);
    }
    AIWorkflowDispatcher.claim(run, run);
  }
  private class Api extends AIGitPullTest.Mock {
    List<String> log = new List<String>();
    public override HttpResponse respond(HttpRequest req) {
      String url = req.getEndpoint();
      if (req.getMethod() != 'GET')
        log.add(url.substringAfterLast('/'));
      HttpResponse res = super.respond(req);
      if (
        (scenario == 'lostBranch' && url.endsWith('/git/refs')) ||
        (scenario == 'lostCommit' && url.endsWith('/git/commits'))
      )
        throw new CalloutException('timeout');
      return res;
    }
  }
  private static void described(String text) {
    AIGitPublication.State s = saved();
    for (
      String wanted : new List<String>{
        'Developer validation · unit · passed',
        'Independent QA · syntax · passed',
        '- AC1 (TC1) · Passed',
        '- APPROVE · 0 blocking · 1 other findings',
        'No checks ran on this pull request branch.',
        'Not executed: lint, build, static analysis, Apex tests, Salesforce org validation.',
        'Base commit ' + BASE,
        s.identity,
        s.digest,
        s.patchHash,
        'Approval reference ' + s.approval,
        '- CREATE probe.js'
      }
    )
      Assert.isTrue(text.contains(wanted), wanted + '\n' + text);
    for (
      String denied : new List<String>{
        'did not run automated tests',
        'https://',
        'module.exports',
        'checked',
        '.salesforce.com'
      }
    )
      Assert.isFalse(text.contains(denied), denied + '\n' + text);
  }
  private static void play(List<String> steps) {
    for (Integer i = 0; i < steps.size(); i++)
      go(steps[i], 'In Progress');
  }

  @IsTest
  static void publishesApprovedImplementation() {
    AIGitPublication.State bound = saved();
    AIExecutionContext c = load();
    Map<String, String> states = new Map<String, String>();
    for (AIPublicationGate.Gate g : bound.gates)
      states.put(g.kind, g.status);
    Assert.areEqual(
      new Map<String, String>{
        'design' => 'Passed',
        'validation' => 'Passed',
        'qa' => 'Passed',
        'review' => 'Passed'
      },
      states
    );
    Assert.areEqual('c'.repeat(40), bound.expectedTree);
    Assert.areEqual(c.debugging.verifiedVersion, bound.verifiedPatch);
    Assert.areEqual(BASE, bound.snap.commitSha);
    Assert.isTrue(bound.requirementText.contains('probe.js'));
    Assert.isTrue(bound.design.startsWith('DESIGN result'));
    Assert.areEqual(1, bound.revisions.size());
    // The screen receives trusted evidence, not a client-side conclusion.
    Map<String, Object> screen = (Map<String, Object>) JSON.deserializeUntyped(
      AIApprovalController.publication(gate().Id)
    );
    Map<String, Object> evidence = (Map<String, Object>) screen.get('evidence');
    Assert.areEqual(true, evidence.get('ready'));
    Assert.isTrue(((String) evidence.get('diff')).contains('probe.js'));
    Assert.areEqual(1, ((List<Object>) evidence.get('cases')).size());
    Assert.isNull(screen.get('problem'));

    approve(bound.identity);
    Assert.areEqual(
      'publish',
      AIRunService.state(bound.run).Current_Node_Key__c
    );
    Test.startTest();
    // Preflight, branch, commit, reference, verification, nonce, pull request.
    play(new List<String>{ null, null, null, null, null, null, null });
    go(null, 'Completed');
    Test.stopTest();
    AIGitPublication.State done = saved();
    Assert.areEqual('Verified', done.phase);
    Assert.areEqual(done.expectedTree, done.tree);
    Assert.areEqual(4, done.integrity.size());
    Assert.areEqual(bound.identity, done.identity);
    Assert.areEqual(bound.version, done.version);
    List<AIPublicationGate.Outcome> results = results();
    Assert.areEqual(2, results.size());
    Assert.areEqual('Published', results[0].status);
    AIPublicationGate.Outcome last = results[1];
    Assert.areEqual('Pull request open', last.status);
    Assert.isFalse(last.merged);
    Assert.areEqual(7, last.pullNumber);
    Assert.areEqual(done.revision, last.commitSha);
    Assert.areEqual(done.approval, last.approvalId);
    Assert.areEqual(done.patchHash, last.implementationHash);
    Assert.areEqual(6, last.integrity.size());
    AI_Step_Run__c pull = [
      SELECT Id
      FROM AI_Step_Run__c
      WHERE Node_Key__c = 'pull'
    ];
    Assert.isNotNull(
      AIRunMonitoringService.inspect(done.run, pull.Id).get('publicationResult')
    );
    // The same approval cannot publish again.
    try {
      AIApprovalController.publishChanges(done.approval, false);
      Assert.fail();
    } catch (AuraHandledException e) {
      Assert.isTrue(e.getMessage().contains('already published'));
    }
  }
  private static List<AIPublicationGate.Outcome> results() {
    List<AIPublicationGate.Outcome> found = new List<AIPublicationGate.Outcome>();
    for (ContentVersion v : [
      SELECT VersionData
      FROM ContentVersion
      WHERE Title = 'Publication result'
      ORDER BY CreatedDate, Id
    ])
      found.add(
        (AIPublicationGate.Outcome) JSON.deserialize(
          v.VersionData.toString(),
          AIPublicationGate.Outcome.class
        )
      );
    return found;
  }
  @IsTest
  static void staleScreen() {
    for (String shown : new List<String>{ 'f'.repeat(64), null })
      try {
        approve(shown);
        Assert.fail();
      } catch (AuraHandledException e) {
        Assert.isTrue(
          e.getMessage().contains('shows an earlier implementation'),
          e.getMessage()
        );
      }
    Assert.areEqual('Pending', gate().Status__c);
    Assert.areEqual('Validated', saved().phase);
  }
  // Each case changes one fact of an otherwise approvable implementation.
  @IsTest
  static void missingEvidence() {
    Map<String, String> cases = new Map<String, String>{
      'designReview' => 'MISSING_DESIGN_APPROVAL',
      'inspect' => 'MISSING_VALIDATION',
      'verify' => 'MISSING_QA',
      'review' => 'MISSING_REVIEW'
    };
    for (String node : cases.keySet()) {
      AIExecutionContext c = load();
      AIGitPublication.State s = saved();
      c.outputs.remove(node);
      try {
        AIPublicationGate.current(c, 'approve', s);
        Assert.fail(node);
      } catch (AIChangeSet.InvalidException e) {
        Assert.areEqual('IMPLEMENTATION_CHANGED', e.getMessage());
      }
      AIPublicationGate.bind(c, 'approve', s);
      blocked(s, cases.get(node));
    }
    AIExecutionContext c = load();
    AIGitPublication.State s = saved();
    c.qa.outcome = 'Failed';
    AIPublicationGate.bind(c, 'approve', s);
    blocked(s, 'MISSING_QA');
    try {
      AIPublicationGate.publishable(s, c.workflow, 'approve');
      Assert.fail();
    } catch (AIChangeSet.InvalidException e) {
      Assert.areEqual('MISSING_QA', e.getMessage());
    }
  }
  private static void blocked(AIGitPublication.State s, String code) {
    try {
      AIPublicationGate.ready(s);
      Assert.fail(code);
    } catch (AIChangeSet.InvalidException e) {
      Assert.areEqual(code, e.getMessage());
    }
  }
  private static AIPublicationGate.Gate find(
    AIGitPublication.State s,
    String kind
  ) {
    for (AIPublicationGate.Gate g : s.gates)
      if (g.kind == kind)
        return g;
    return null;
  }
  private static void rejects(AIGitPublication.State s, String code) {
    // A consistent identity proves the evidence itself is checked.
    s.identity = AIPublicationGate.fingerprint(s);
    try {
      AIGitPublication.artifact(s);
      Assert.fail(code);
    } catch (AIChangeSet.InvalidException e) {
      Assert.areEqual(code, e.getMessage());
    }
  }
  private static Id file(String body) {
    return AIExecutionContext.saveVersion(saved().run, body);
  }
  @IsTest
  static void staleOrForeignEvidence() {
    AIGitPublication.State s = saved();
    s.patchHash = 'f'.repeat(64);
    try {
      AIGitPublication.artifact(s);
      Assert.fail();
    } catch (AIChangeSet.InvalidException e) {
      Assert.areEqual('INVALID_BINDING', e.getMessage());
    }
    rejects(s, 'STALE_VALIDATION');
    s = saved();
    s.digest = 'f'.repeat(64);
    rejects(s, 'ARTIFACT_CHANGED');
    s = saved();
    s.repositoryId = '99';
    rejects(s, 'STALE_VALIDATION');
    s = saved();
    s.snap.commitSha = REV;
    rejects(s, 'STALE_VALIDATION');
    s = saved();
    s.source = find(s, 'qa').step;
    rejects(s, 'STALE_VALIDATION');
    s = saved();
    s.expectedTree = REV;
    rejects(s, 'STALE_VALIDATION');
    // QA evidence that failed, although its hash is consistent.
    s = saved();
    AICiGate.Report proof = (AICiGate.Report) JSON.deserialize(
      AIRemediation.file(s.qaReport),
      AICiGate.Report.class
    );
    proof.qa.outcome = 'Failed';
    String raw = JSON.serialize(proof);
    AIPublicationGate.Gate qa = find(s, 'qa');
    s.qaReport = file(raw);
    s.qaHash = AIChangeSet.hash(raw);
    rejects(s, 'STALE_QA');
    qa.version = s.qaReport;
    qa.digest = s.qaHash;
    rejects(s, 'STALE_QA');
    // A review of another implementation, then one with a blocking finding.
    s = saved();
    AIPublicationGate.Gate review = find(s, 'review');
    for (
      String code : new List<String>{ 'STALE_REVIEW', 'BLOCKING_FINDINGS' }
    ) {
      AIFeedback.Review report = (AIFeedback.Review) JSON.deserialize(
        AIRemediation.file(find(saved(), 'review').version),
        AIFeedback.Review.class
      );
      if (code == 'STALE_REVIEW')
        report.evaluated.proposalVersion = s.qaReport;
      else
        report.findings[0].blocking = true;
      raw = JSON.serialize(report);
      review.version = file(raw);
      review.digest = AIChangeSet.hash(raw);
      s.reviews = new Map<String, String>{
        String.valueOf(review.version) => review.digest
      };
      rejects(s, code);
    }
    s = saved();
    find(s, 'design').approval = s.approval;
    rejects(s, 'DESIGN_APPROVAL_CHANGED');
  }
  @IsTest
  static void replacedAfterApproval() {
    AIGitPublication.State s = saved();
    approve(s.identity);
    insert new ContentVersion(
      ContentDocumentId = [
        SELECT ContentDocumentId
        FROM ContentVersion
        WHERE Id = :s.version
      ]
      .ContentDocumentId,
      Title = 'Different',
      PathOnClient = 'changed.txt',
      VersionData = Blob.valueOf('changed')
    );
    Test.startTest();
    go('advanced', 'Failed:ARTIFACT_REPLACED');
    Test.stopTest();
    Assert.areEqual('Approved', saved().phase);
    AIPublicationGate.Outcome outcome = results()[0];
    Assert.areEqual('Failed', outcome.status);
    Assert.areEqual('ARTIFACT_REPLACED', outcome.errorCode);
    Assert.isTrue(outcome.error.contains('never substitutes'));
  }
  @IsTest
  static void drift() {
    AIGitPublication.State s = saved();
    approve(s.identity);
    Test.startTest();
    go('advanced', 'Failed:BASE_ADVANCED_REFRESH_PROPOSAL');
    Test.stopTest();
    AIGitPublication.State after = saved();
    Assert.areEqual(s.version, after.version);
    Assert.areEqual(BASE, after.snap.commitSha);
    Assert.isNull(after.revision);
    Assert.areEqual('Approved', gate().Status__c);
    AI_Step_Run__c step = [
      SELECT Id
      FROM AI_Step_Run__c
      WHERE Node_Key__c = 'publish'
    ];
    Assert.isTrue(
      ((String) AIRunMonitoringService.inspect(s.run, step.Id).get('error'))
        .contains('Start a new run')
    );
  }
  @IsTest
  static void driftAfterBranch() {
    approve(saved().identity);
    Test.startTest();
    play(new List<String>{ null, null });
    go('advanced', 'Failed:BASE_ADVANCED_REFRESH_PROPOSAL');
    Test.stopTest();
    Assert.isNull(saved().revision);
  }
  @IsTest
  static void differentTree() {
    approve(saved().identity);
    Test.startTest();
    play(new List<String>{ null, null });
    go('tree', 'Failed:CONTENT_MISMATCH');
    Test.stopTest();
    Assert.areEqual('CONTENT_MISMATCH', results()[0].errorCode);
  }
  @IsTest
  static void differentContent() {
    approve(saved().identity);
    Test.startTest();
    play(new List<String>{ null, null });
    go('blob', 'Failed:CONTENT_MISMATCH');
    Test.stopTest();
  }
  @IsTest
  static void qaFilesNeverPublished() {
    approve(saved().identity);
    AIChangeSet.Artifact approved = AIGitPublication.artifact(saved());
    Assert.areEqual(1, approved.proposal.files.size());
    Assert.areEqual('probe.js', approved.proposal.files[0].path);
    Test.startTest();
    play(new List<String>{ null, null, null, null });
    // GitHub reports the approved file plus qa/TC1.json.
    go('extra', 'Failed:COMPARE_MISMATCH');
    Test.stopTest();
    Assert.areNotEqual('Verified', saved().phase);
  }
  @IsTest
  static void recoversLostResponses() {
    approve(saved().identity);
    Test.startTest();
    play(
      new List<String>{
        null,
        'lostBranch',
        'resume',
        'lostCommit',
        null,
        null,
        null,
        null,
        'timeout'
      }
    );
    go(null, 'Completed');
    Test.stopTest();
    AIGitPublication.State s = saved();
    Assert.areEqual('Verified', s.phase);
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM AI_Step_Run__c WHERE Node_Key__c = 'pull']
    );
  }
  @IsTest
  static void unexpectedBranch() {
    approve(saved().identity);
    Test.startTest();
    go('foreign', 'Failed:BRANCH_EXISTS_START_NEW_RUN');
    Test.stopTest();
    Assert.isNull(saved().reserved);
  }
  @IsTest
  static void foreignCommitOnReservedBranch() {
    approve(saved().identity);
    Test.startTest();
    go(null, 'In Progress');
    go('foreign', 'Failed:BRANCH_EXISTS_START_NEW_RUN');
    Test.stopTest();
    Assert.areEqual(true, saved().reserved);
  }
  // Approvals opened before this release keep working, with today's checks.
  @IsTest
  static void earlierApprovals() {
    AIGitPublication.State s = saved();
    String identity = s.identity;
    s.identity = null;
    s.gates = null;
    s.expectedTree = null;
    s.workflowHash = null;
    AIGitPublication.save(s);
    Map<String, Object> screen = (Map<String, Object>) JSON.deserializeUntyped(
      AIApprovalController.publication(s.approval)
    );
    Assert.isNull(((Map<String, Object>) screen.get('evidence')).get('gates'));
    try {
      AIPublicationGate.publishable(s, load().workflow, 'approve');
      Assert.fail();
    } catch (AIChangeSet.InvalidException e) {
      Assert.areEqual('APPROVAL_RENEWAL_REQUIRED', e.getMessage());
    }
    gate();
    approve(null);
    Assert.areEqual(identity, saved().identity);
    Assert.areEqual('Approved', saved().phase);
  }
  // Workflows can apply an implementation without running validation commands,
  // or place an approval before a required check.
  @IsTest
  static void otherWorkflowShapes() {
    AIExecutionContext c = load();
    AIGitPublication.State s = saved();
    c.workflow.getNode('inspect').config.remove('validation');
    AIPublicationGate.bind(c, 'approve', s);
    Assert.areEqual('Passed', find(s, 'application').status);
    AIGitPublication.artifact(s);

    c = load();
    AIPublicationGate.bind(c, 'verify', s);
    Assert.areEqual('Later', find(s, 'review').status);
    AIPublicationGate.ready(s);
    try {
      AIPublicationGate.publishable(s, c.workflow, 'approve');
      Assert.fail();
    } catch (AIChangeSet.InvalidException e) {
      Assert.areEqual('GATES_AFTER_APPROVAL', e.getMessage());
    }
    // A reviewer without a structured report is shown, never counted as proof.
    c.workflow.getNode('review').config.remove('feedbackTargets');
    AIPublicationGate.bind(c, 'approve', s);
    Assert.areEqual('Read by approver', find(s, 'advisory').status);
    Assert.isNull(find(s, 'review'));
  }
  @IsTest
  static void workflowRules() {
    AI_Workflow__c w = AIWorkflowTest.draft();
    w.Max_Steps__c = 150;
    w.Definition_JSON__c = graph();
    AIWorkflowValidator.Result valid = AIWorkflowValidator.validate(w);
    Assert.isTrue(valid.isValid, JSON.serialize(valid));
    // Validation, QA or review that a route can skip, or that runs too late.
    for (
      String bad : new List<String>{
        graph()
          .replace(
            '"success":"approve","failure":"failed"',
            '"success":"approve","failure":"approve"'
          ),
        graph()
          .replace(
            '"changeSetSourceNodeId":"dev","maxRevisions":2,"feedbackTargets":{"implementation":"dev","design":"design","requirement":"ba"}},"transitions":{"approved":"publish"}',
            '"changeSetSourceNodeId":"dev"},"transitions":{"approved":"publish"}'
          )
          .replace('"success":"inspect"', '"success":"approve"')
          .replace('"success":"done"', '"success":"inspect"')
          .replace(
            '"success":"approve","failure":"failed"}},{"id":"approve"',
            '"success":"done","failure":"failed"}},{"id":"approve"'
          )
      }
    ) {
      w.Definition_JSON__c = bad;
      AIWorkflowValidator.Result result = AIWorkflowValidator.validate(w);
      Assert.isFalse(result.isValid, bad);
      Assert.isTrue(
        JSON.serialize(result).contains('Publication must follow'),
        JSON.serialize(result)
      );
    }
    AIWorkflowDefinition d = AIWorkflowParser.parse(graph());
    d.getNode('approve').config.remove('changeSetSourceNodeId');
    AIPublicationGate.configure(d);
  }
  @IsTest
  static void exactFiles() {
    // Known Git blob identity for "hello\n".
    Assert.areEqual(
      'ce013625030ba8dba906f756967f9e9ca394464a',
      AIPublicationGate.blobSha('hello\n')
    );
    AIChangeSet p = AIChangeSet.parse(AIGitPublicationTest.proposal());
    String fresh = AIPublicationGate.blobSha('new');
    String edit =
      '{"filename":"edit.md","status":"modified","sha":"' +
      AIPublicationGate.blobSha('updated') +
      '"}';
    List<Object> files = (List<Object>) JSON.deserializeUntyped(
      '[{"filename":"new.md","previous_filename":"remove.md","status":"renamed","sha":"' +
        fresh +
        '"},' +
        edit +
        ']'
    );
    AIPublicationGate.match(files, p, 'COMPARE_MISMATCH');
    for (
      String bad : new List<String>{
        '[]',
        '[' +
        edit +
        ']',
        '[{"filename":"new.md","previous_filename":"other.md","status":"renamed","sha":"' +
        fresh +
        '"},' +
        edit +
        ']',
        '[{"filename":"edit.md","status":"changed","sha":"' +
        fresh +
        '"}]'
      }
    )
      try {
        AIPublicationGate.match(
          (List<Object>) JSON.deserializeUntyped(bad),
          p,
          'COMPARE_MISMATCH'
        );
        Assert.fail(bad);
      } catch (AIChangeSet.InvalidException e) {
        Assert.areEqual('COMPARE_MISMATCH', e.getMessage());
      }
  }
}
