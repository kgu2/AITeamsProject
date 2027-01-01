@IsTest
private class AIRemediationTest {
  @TestSetup
  static void seed() {
    AIGitPublicationTest.setupWorkflow(true, 'fix');
  }
  private class Mock implements HttpCalloutMock {
    AICiTest.Mock ci = new AICiTest.Mock();
    AIGitPullTest.Mock pulls = new AIGitPullTest.Mock();
    String mode;
    public HttpResponse respond(HttpRequest req) {
      String url = req.getEndpoint();
      ci.mode = mode == 'failed' ? 'failure' : 'success';
      ci.event = 'pull_request';
      String parent = 'd'.repeat(40),
        next = '1'.repeat(40),
        tree = '2'.repeat(40);
      HttpResponse res = new HttpResponse();
      res.setStatusCode(200);
      if (mode.startsWith('fix')) {
        Assert.isFalse(url.endsWith('/git/refs'));
        if (url.contains('/pulls')) {
          Assert.areEqual('GET', req.getMethod());
          AIGitPublication.State s = AIGitPublicationTest.saved();
          res = pulls.respond(req);
          if (mode != 'fixed')
            res.setBody(
              res.getBody()
                .replace('"sha":"' + s.revision + '"', '"sha":"' + parent + '"')
            );
          return res;
        }
        if (url.contains('/git/ref/heads/')) {
          res.setBody(
            '{"ref":"refs/heads/' +
              url.substringAfter('/heads/') +
              '","object":{"sha":"' +
              (mode == 'fixed'
                ? next
                : mode == 'fixmoved' ? '9'.repeat(40) : parent) +
              '"}}'
          );
        } else if (url.endsWith('/git/trees')) {
          Assert.isTrue(req.getBody().contains('c'.repeat(40)));
          res.setBody('{"sha":"' + tree + '"}');
          res.setStatusCode(201);
        } else if (url.endsWith('/git/commits')) {
          Assert.isTrue(req.getBody().contains(parent));
          res.setBody('{"sha":"' + next + '"}');
          res.setStatusCode(201);
        } else if (url.endsWith('/git/commits/' + next)) {
          res.setBody(
            '{"sha":"' +
              next +
              '","tree":{"sha":"' +
              tree +
              '"},"parents":[{"sha":"' +
              parent +
              '"}]}'
          );
        } else if (url.contains('/git/refs/heads/')) {
          Assert.areNotEqual('fixmoved', mode);
          Assert.areEqual('PATCH', req.getMethod());
          Assert.isTrue(req.getBody().contains('"force":false'));
          res.setBody('{}');
        } else if (url.contains('/compare/'))
          res.setBody(
            '{"ahead_by":1,"files":' +
              AIGitPublicationTest.published(null) +
              '}'
          );
        else {
          res = ci.respond(req);
          if (url.contains('/actions/'))
            res.setBody(
              res.getBody()
                .replace('"id":700', '"id":701')
                .replace('"run_id":700', '"run_id":701')
            );
        }
        return res;
      }
      if (url.contains('/pulls'))
        return pulls.respond(req);
      // A pending check must never be a reason to stop the repair.
      if (mode == 'analysis' && url.startsWith('callout:OpenAI'))
        Assert.isTrue(
          req.getBody().contains('never a reason for HUMAN_REQUIRED')
        );
      res = ci.respond(req);
      if (mode == 'developer') {
        if (url.contains('/git/trees/'))
          res.setBody(res.getBody().replace('b'.repeat(40), 'c'.repeat(40)));
        if (
          url.startsWith('callout:OpenAI') &&
          res.getBody().contains('output_text')
        ) {
          AIChangeSet proposal = AIChangeSet.parse(
            AIGitPublicationTest.proposal()
          );
          proposal.files.remove(2);
          proposal.files.remove(0);
          proposal.files[0].content = 'Corrected';
          res.setBody(
            res.getBody()
              .replace(
                JSON.serialize(AIGitPublicationTest.proposal()),
                JSON.serialize(JSON.serialize(proposal))
              )
          );
        }
      }
      return res;
    }
  }
  @future(callout=true)
  static void go(Id run, String mode, Boolean claim) {
    AIWorkflowDispatcher.simulate = true;
    Mock api = new Mock();
    api.mode = mode;
    Test.setMock(HttpCalloutMock.class, api);
    if (mode == 'fixbuild') {
      AIGitPublication.State s = AIGitPublicationTest.saved();
      Assert.areEqual(1, s.correctionAttempt);
      Assert.areEqual('Validated', s.phase);
      Assert.areNotEqual(s.previousApproval, s.approval);
      AIApprovalService.approve(s.approval, 'Reviewed');
      AIWorkflowDispatcher.claim(run, run);
      return;
    }
    String result = AIGitPublicationTest.step(run);
    AI_Run__c row = AIRunService.state(run);
    if (mode == 'instructions') {
      AIExecutionContext restored = AIExecutionContext.load(row);
      Assert.areEqual('d'.repeat(40), restored.conversation.commitSha);
      Assert.areEqual(
        'a'.repeat(40),
        AIContextTrace.baseline(restored).get('commitSha')
      );
      Assert.areEqual('SUCCESS', restored.conversation.instructionStatus);
      Assert.areEqual(0, restored.conversation.rounds);
    }
    Assert.areEqual(
      mode == 'gate'
        ? 'Waiting for Approval'
        : mode == 'finish'
            ? 'Completed'
            : mode == 'fixmoved' ? 'Failed' : 'In Progress',
      result,
      mode + ' ' + row.Current_Node_Key__c + ' ' + row.Error_Details__c
    );
    if (claim)
      AIWorkflowDispatcher.claim(run, run);
  }
  private static Id prepare(Boolean finish) {
    return prepare(finish, false);
  }
  private static Id prepare(Boolean finish, Boolean moved) {
    AIGitPublication.State s = AIGitPublicationTest.saved();
    Id run = s.run;
    AIApprovalService.approve(s.approval, 'Approved');
    AIWorkflowDispatcher.claim(run, run);
    Test.startTest();
    for (Integer i = 0; i < 5; i++)
      go(run, 'initial', i == 4);
    go(run, 'initial', false);
    go(run, 'initial', true);
    go(run, 'failed', true);
    go(run, 'analysis', true);
    // The correction reads project guidance at the verified PR head first.
    go(run, 'instructions', false);
    go(run, 'developer', false);
    go(run, 'developer', false);
    go(run, 'developer', true);
    go(run, 'review', true);
    go(run, 'review', true);
    go(run, 'gate', false);
    if (moved) {
      go(run, 'fixbuild', false);
      go(run, 'fixmoved', false);
    } else if (finish) {
      go(run, 'fixbuild', false);
      go(run, 'fix', false);
      go(run, 'fix', false);
      go(run, 'fixed', true);
      go(run, 'fixed', true);
      go(run, 'fixed', true);
      go(run, 'finish', false);
    }
    Test.stopTest();
    return run;
  }
  @IsTest
  static void corrected() {
    Id run = prepare(true);
    AIExecutionContext c = AIExecutionContext.load(AIRunService.state(run));
    Assert.areEqual(701, c.ci.externalId);
    Assert.areEqual('success', c.ci.conclusion);
    Assert.areEqual(7, c.ci.prNumber);
    Assert.areEqual('1'.repeat(40), c.ci.published);
    Assert.areEqual(1, c.fix.history.size());
    Assert.isTrue(
      AICiGate.view(run, c.fix.latest().failedStep, false)
        .contains('CI_GATE_FAILED')
    );
    Assert.isTrue(
      AICiGate.view(run, c.fix.latest().failedStep, false)
        .contains('Expected one card')
    );
    Assert.areEqual(
      new List<String>{ 'Expected one card' },
      AIBuildService.problems(run, c.fix.latest().failedStep)
    );
  }
  @IsTest
  static void revision() {
    Id run = prepare(false);
    AIGitPublication.State s = AIGitPublicationTest.saved();
    AIApprovalService.requestChanges(s.approval, 'Clarify docs');
    AIExecutionContext c = AIExecutionContext.load(AIRunService.state(run));
    Assert.areEqual('dev', c.currentNode);
    Assert.areEqual(1, c.fix.history.size());
    Assert.isFalse(c.outputs.containsKey('qa'));
    Assert.isNotNull(c.fix.latest().analysisVersion);
    // A reviewer can ask for new wording while the corrected content stays.
    AIChangeSet.Artifact same = (AIChangeSet.Artifact) JSON.deserialize(
      AIRemediation.file(s.version),
      AIChangeSet.Artifact.class
    );
    String digest = c.fix.latest().correctionHash;
    Assert.isNotNull(digest);
    AIRemediation.protect(c, same);
    Assert.areEqual(digest, c.fix.latest().correctionHash);
    // The content of an earlier corrective cycle stays blocked in a revision.
    AIRemediation.Cycle later = new AIRemediation.Cycle();
    later.proposalVersion = c.fix.latest().proposalVersion;
    c.fix.history.add(later);
    try {
      AIRemediation.protect(c, same);
      Assert.fail('Earlier correction');
    } catch (AIChangeSet.InvalidException ex) {
      Assert.areEqual('REPEATED_CORRECTION', ex.getMessage());
    }
  }
  @IsTest
  static void reject() {
    Id run = prepare(false);
    AIApprovalService.reject(
      AIGitPublicationTest.saved().approval,
      'Outside design'
    );
    Assert.areNotEqual('In Progress', AIRunService.state(run).Status__c);
  }
  @IsTest
  static void movedBranch() {
    Id run = prepare(false, true);
    Assert.areEqual('Failed', AIRunService.state(run).Status__c);
    AIGitPublication.State s = AIGitPublicationTest.saved();
    Assert.areEqual(1, s.correctionAttempt);
    Assert.isNull(s.revision);
    Assert.areEqual(
      'UNEXPECTED_BRANCH_HEAD',
      [
        SELECT Error_Code__c
        FROM AI_Step_Run__c
        WHERE Run__c = :run AND Status__c = 'Failed'
        ORDER BY Sequence__c DESC
        LIMIT 1
      ]
      .Error_Code__c
    );
  }
  @IsTest
  static void cancellation() {
    Id run = prepare(false);
    AICancellationService.cancel(run);
    Assert.areEqual('Cancelled', AIRunService.state(run).Status__c);
    Assert.isNull(AIGitPublicationTest.saved().revision);
  }
  @IsTest
  static void unsafeScope() {
    AIGitPublication.State s = AIGitPublicationTest.saved();
    AIExecutionContext c = AIExecutionContext.load(AIRunService.state(s.run));
    c.fix = new AIRemediation.State();
    c.fix.pull = new AIGitPull.Result();
    AIRemediation.Cycle h = new AIRemediation.Cycle();
    h.proposalVersion = s.version;
    c.fix.history.add(h);
    AIChangeSet.Artifact a = (AIChangeSet.Artifact) JSON.deserialize(
      c.getOutput('dev'),
      AIChangeSet.Artifact.class
    );
    a.proposal.files.remove(2);
    a.proposal.files.remove(0);
    for (
      String sample : new List<String>{
        'it.skip()',
        'ignore',
        'bypass',
        'unrelated'
      }
    ) {
      a.proposal.files[0].content = sample;
      if (sample == 'unrelated')
        a.proposal.files[0].path = 'unrelated.md';
      try {
        AIRemediation.protect(c, a);
        Assert.fail('Unsafe change');
      } catch (AIChangeSet.InvalidException ex) {
        Assert.areEqual('CORRECTION_SCOPE_DENIED', ex.getMessage());
      }
    }
    a.proposal.files[0].path = 'edit.md';
    AIRemediation.protect(c, a);
    try {
      AIRemediation.protect(c, a);
      Assert.fail('Duplicate');
    } catch (AIChangeSet.InvalidException ex) {
      Assert.areEqual('REPEATED_CORRECTION', ex.getMessage());
    }
  }
  @IsTest
  static void invalidConfig() {
    AIExecutionContext c = AIExecutionContext.load(
      AIRunService.state(AIGitPublicationTest.saved().run)
    );
    AIWorkflowDefinition.Node n = c.workflow.getNode('ci');
    n.config.put('maxCorrections', 4);
    try {
      AIRemediation.validate(c.workflow, n, new Set<String>{ 'developer' });
      Assert.fail('limit');
    } catch (AIChangeSet.InvalidException expected) {
    }
    n.config.put('maxCorrections', 2);
    n.config.put('analysisNodeId', 'dev');
    try {
      AIRemediation.validate(c.workflow, n, new Set<String>{ 'developer' });
      Assert.fail('producer');
    } catch (AIChangeSet.InvalidException expected) {
    }
  }
  @IsTest
  static void rules() {
    AICiGate.Report r = new AICiGate.Report();
    r.externalStatus = 'completed';
    r.conclusion = 'failure';
    Assert.areEqual(
      'INSUFFICIENT_EVIDENCE',
      AIRemediation.classify(r, 'Build')
    );
    AICiApi.Job job = new AICiApi.Job();
    job.conclusion = 'failure';
    r.jobs.add(job);
    AICiApi.JobStep item = new AICiApi.JobStep();
    item.conclusion = 'failure';
    job.steps = new List<AICiApi.JobStep>{ item };
    for (
      String label : new List<String>{
        'Setup runner',
        'Install dependencies',
        'Login',
        'Unclear',
        'Build',
        'Assertions'
      }
    ) {
      item.name = label;
      String reason = AIRemediation.classify(r, label);
      Assert.areEqual(
        label == 'Build' || label == 'Assertions',
        reason == 'BUILD' || reason == 'TEST',
        label
      );
    }
    AIExecutionContext c = AIExecutionContext.load(
      AIRunService.state(AIGitPublicationTest.saved().run)
    );
    c.currentNode = 'ci';
    c.fix = new AIRemediation.State();
    AIRemediation.Cycle h = new AIRemediation.Cycle();
    c.fix.history.add(h);
    r.maxCorrections = 1;
    Assert.areEqual('ATTEMPT_LIMIT', AIRemediation.decision(c, r));
    r.maxCorrections = 3;
    h.fingerprint = AIChangeSet.hash(JSON.serialize(r.failures));
    Assert.areEqual('REPEATED_FAILURE', AIRemediation.decision(c, r));

    // A new error in the same step may be corrected. The same one may not.
    r.errors = new List<AICiApi.Finding>{ finding('Expected 1 card', 4) };
    Assert.areNotEqual('REPEATED_FAILURE', AIRemediation.decision(c, r));
    h.fingerprint = AIRemediation.fingerprint(r);
    r.errors = new List<AICiApi.Finding>{ finding('Expected 2 card', 9) };
    Assert.areEqual('REPEATED_FAILURE', AIRemediation.decision(c, r));
  }
  private static AICiApi.Finding finding(String text, Integer line) {
    AICiApi.Finding f = new AICiApi.Finding();
    f.annotation_level = 'failure';
    f.path = '/home/runner/work/demo/force-app/main/a.test.js';
    f.title = 'Unit';
    f.message = text;
    f.start_line = line;
    return f;
  }
  @IsTest
  static void reportedErrorsAreFiltered() {
    List<AICiApi.Finding> raw = new List<AICiApi.Finding>{
      finding('Process completed with exit code 1.', 1),
      finding(
        '\u001B[31mFailed\u001B[0m see https://example.com/x ' +
        'a1B2'.repeat(12),
        2
      ),
      finding('password=example-value', 3),
      finding('word '.repeat(200), 4)
    };
    AICiApi.Finding notice = finding('Only a warning', 5);
    notice.annotation_level = 'warning';
    raw.add(notice);
    List<AICiApi.Finding> kept = AICiGate.errors(raw);
    Assert.areEqual(3, kept.size());
    Assert.areEqual('Failed see [link] [value]', kept[0].message);
    Assert.areEqual('force-app/main/a.test.js', kept[0].path);
    Assert.areEqual('Withheld', kept[1].message);
    Assert.areEqual(600, kept[2].message.length());
    for (Integer i = 0; i < 9; i++)
      raw.add(finding('Problem ' + i, i));
    Assert.areEqual(5, AICiGate.errors(raw).size());
  }
  @IsTest
  static void onlyOwnTestsMayBeCorrected() {
    String path = 'force-app/main/default/lwc/card/__tests__/card.test.js';
    String before = 'it("shows a card", () => {\n  expect(a).toBe(1);\n});\n';
    String better = before.replace('toBe(1)', 'toEqual(1)');
    Assert.isTrue(ownTest('CREATE', path, better, before));
    Assert.isTrue(
      ownTest(
        'CREATE',
        path,
        better + 'it("shows it twice", () => {\n  expect(b).toBe(2);\n});\n',
        before
      )
    );
    // Tests that existed before this run stay unchanged.
    Assert.isFalse(ownTest('UPDATE', path, better, before));
    Assert.isFalse(ownTest('CREATE', path, better, null));
    Assert.isFalse(ownTest('CREATE', 'jest.config.js', better, before));
    for (
      String weaker : new List<String>{
        better.replace('it(', 'it.skip('),
        better.replace('it(', 'xit('),
        better.replace('it(', 'it.only('),
        better.replace('shows a card', 'does nothing'),
        better.replace('expect(a).toEqual(1);', ''),
        '/* eslint-disable */' + better
      }
    )
      Assert.isFalse(ownTest('CREATE', path, weaker, before), weaker);
  }
  private static Boolean ownTest(
    String first,
    String path,
    String content,
    String before
  ) {
    AIChangeSet original = new AIChangeSet();
    AIChangeSet.Change created = new AIChangeSet.Change();
    created.operation = first;
    created.path = path;
    original.files = new List<AIChangeSet.Change>{ created };
    AIChangeSet.Change item = new AIChangeSet.Change();
    item.operation = 'UPDATE';
    item.path = path;
    item.content = content;
    return AIRemediation.permittedTest(original, item, before);
  }
  @IsTest
  static void disabledButtonsAreOrdinaryMarkup() {
    AIChangeSet.Change item = new AIChangeSet.Change();
    item.path = 'force-app/main/default/lwc/card/card.html';
    item.content = '<button disabled={busy}></button>';
    Assert.isTrue(AIRemediation.permittedCorrection(item));
    item.path = 'force-app/main/default/classes/Card.cls';
    Assert.isFalse(AIRemediation.permittedCorrection(item));
  }
}
