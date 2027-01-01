@IsTest
public class AIFeedbackTest {
  public static final String GRAPH =
    '{"schemaVersion":1,"startNode":"start","nodes":[' +
    '{"id":"start","type":"start","config":{"maxFeedbackCycles":3},"transitions":{"success":"ba"}},' +
    '{"id":"ba","type":"agent","agentKey":"business_analyst","transitions":{"success":"design","failure":"failed"}},' +
    '{"id":"design","type":"agent","agentKey":"solution_architect","transitions":{"success":"designReview","failure":"failed"}},' +
    '{"id":"designReview","type":"approval","label":"Design review","config":{"assignment":"runInitiator","instructions":"Check design","feedbackTargets":{"design":"design","requirement":"ba"}},"transitions":{"approved":"dev"}},' +
    '{"id":"dev","type":"agent","agentKey":"developer","config":{"feedbackTargets":{"design":"design"}},"transitions":{"success":"inspect","failure":"failed"}},' +
    '{"id":"inspect","type":"runAutomatedTests","config":{"inspect":true,"changeSetSourceNodeId":"dev","mode":"DISPATCH_WORKFLOW","correlation":true,"validation":"syntax,unit","autoDebug":true},"transitions":{"success":"qa"}},' +
    '{"id":"qa","type":"agent","agentKey":"qa_engineer","transitions":{"success":"verify","failure":"failed"}},' +
    '{"id":"verify","type":"runAutomatedTests","config":{"qaSourceNodeId":"qa","inspect":true,"mode":"DISPATCH_WORKFLOW","correlation":true,"validation":"syntax","feedbackTargets":{"implementation":"dev"}},"transitions":{"success":"review"}},' +
    '{"id":"review","type":"agent","agentKey":"code_reviewer","config":{"feedbackTargets":{"implementation":"dev","design":"design"}},"transitions":{"success":"approve","failure":"failed"}},' +
    '{"id":"approve","type":"approval","label":"Final review","config":{"assignment":"runInitiator","instructions":"Check evidence","changeSetSourceNodeId":"dev","maxRevisions":2,"feedbackTargets":{"implementation":"dev","design":"design","requirement":"ba"}},"transitions":{"approved":"done"}},' +
    '{"id":"done","type":"end","outcome":"Completed"},{"id":"failed","type":"end","outcome":"Failed"}]}';
  private static final String TEXT_GRAPH =
    '{"schemaVersion":1,"startNode":"start","nodes":[' +
    '{"id":"start","type":"start","transitions":{"success":"draft"}},' +
    '{"id":"draft","type":"agent","agentKey":"solution_architect","transitions":{"success":"review","failure":"failed"}},' +
    '{"id":"review","type":"agent","agentKey":"code_reviewer","config":{"feedbackTargets":{"implementation":"draft"}},"transitions":{"success":"done","failure":"failed"}},' +
    '{"id":"done","type":"end","outcome":"Completed"},{"id":"failed","type":"end","outcome":"Failed"}]}';
  private class Mock extends AIWorkspaceInspectionTest.Mock {
    Integer attempt;
    Boolean revising, clarified, correcting;
    public override HttpResponse respond(HttpRequest req) {
      if (!req.getEndpoint().startsWith('callout:OpenAI'))
        return super.respond(req);
      String raw = req.getBody();
      Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(
        raw
      );
      String role = ((String) payload.get('instructions'))
        .substringBefore('\n');
      if (revising) {
        Assert.isTrue(raw.contains('Revision cycle data (untrusted)'), role);
        if (role == 'DEV' && !correcting)
          Assert.isTrue(raw.contains('previousImplementation'));
      }
      if (clarified)
        Assert.isTrue(raw.contains('Keep the export numeric'));
      HttpResponse res = new HttpResponse();
      res.setStatusCode(200);
      if (payload.get('tool_choice') == 'required') {
        res.setBody(
          '{"id":"read","model":"resolved","status":"completed","usage":{"input_tokens":10,"output_tokens":5,"total_tokens":15},"output":[{"type":"function_call","name":"github_get_repository_tree","call_id":"tree_read","arguments":"{}"}]}'
        );
        return res;
      }
      String text = role + ' result ' + (mode == 'same' ? 0 : attempt);
      if (role == 'REVIEW') {
        Assert.isTrue(raw.contains('agentops_review_v1'));
        text = review(mode);
      } else if (role == 'QA')
        text = AIQualityGateTest.plan();
      else if (role == 'DEV')
        text = mode == 'scope' ||
          mode == 'details'
          ? '{"schemaVersion":"1","changeSetId":"demo","summary":"Which module owns this?","tests":"None","limitations":"' +
            (mode == 'scope' ? 'CONFLICTING_SCOPE' : 'MISSING_DETAILS') +
            '","commitMessage":"Unavailable","files":null}'
          : '{"schemaVersion":"1","changeSetId":"demo","summary":"Return ' +
            attempt +
            '","tests":"Inspect","limitations":"None","commitMessage":"Update probe","files":[{"operation":"CREATE","path":"probe.js","content":"module.exports = ' +
            (mode == 'same' ? 1 : attempt) +
            ';"}]}';
      res.setBody(
        '{"id":"mock","model":"resolved","status":"completed","usage":{"input_tokens":10,"output_tokens":5,"total_tokens":15},"output":[{"type":"message","content":[{"type":"output_text","text":' +
          JSON.serialize(text) +
          '}]}]}'
      );
      return res;
    }
  }
  private static AIFeedback.Item finding(String category, Boolean blocking) {
    AIFeedback.Item f = new AIFeedback.Item();
    f.category = category;
    f.blocking = blocking;
    f.severity = blocking ? 'Major' : 'Minor';
    f.issue = blocking ? 'Export is mutable' : 'Consider a comment';
    f.expected = 'Frozen export';
    f.actual = 'Mutable export';
    f.criterion = 'AC1';
    f.file = 'probe.js';
    f.reference = 'line 1';
    f.reproduction = 'Read the module';
    f.evidence = 'Diff';
    f.recommendation = 'Freeze the export';
    return f;
  }
  private static String review(String mode) {
    AIFeedback.Report r = new AIFeedback.Report();
    r.schemaVersion = '1';
    r.summary = 'Reviewed';
    // Blocking findings must win over an approving recommendation.
    r.recommendation = mode == 'conflict' ? 'REQUEST_CHANGES' : 'APPROVE';
    r.findings = new List<AIFeedback.Item>();
    if (mode == 'block')
      r.findings.add(finding('implementation', true));
    if (mode == 'design' || mode == 'requirement')
      r.findings.add(finding(mode, true));
    if (mode == 'minor' || mode == 'block')
      r.findings.add(finding('implementation', false));
    return JSON.serialize(r);
  }
  private static AI_Approval__c pending(Id run) {
    return [
      SELECT Id, Run__c, Step_Run__c, Step_Run__r.Node_Key__c
      FROM AI_Approval__c
      WHERE Status__c = 'Pending' AND Run__c = :run
    ];
  }
  private static AIExecutionContext load(Id run) {
    return AIExecutionContext.load(AIRunService.state(run));
  }
  private static Id onlyRun() {
    return [SELECT Id FROM AI_Run__c LIMIT 1].Id;
  }
  // Advance one external step, then every following gate that needs no callout.
  @future(callout=true)
  private static void turn(Id key, String action, Integer seconds) {
    Id run = key ?? onlyRun();
    AIWorkflowDispatcher.simulate = true;
    AIWorkflowDispatcher.testTime = System.now().addSeconds(seconds);
    if (action.startsWith('decide:')) {
      List<String> parts = action.split(':');
      AI_Approval__c gate = pending(run);
      AIApprovalController.decide(
        gate.Step_Run__c,
        gate.Id,
        parts[1],
        parts[3],
        parts[2] == '' ? null : parts[2],
        AIGitPublicationTest.identity(gate.Id)
      );
    } else {
      AIExecutionContext c = load(run);
      Mock api = new Mock();
      api.report = c.ci;
      if (c.debugging?.latest()?.responseId != null)
        api.candidate = AIRemediation.file(c.debugging.latest().responseId);
      List<String> parts = action.split('=');
      api.mode = parts[0];
      if (parts.size() > 1)
        api.observed = parts[1];
      api.attempt =
        (c.debugging?.history.size() ?? 0) +
        (c.feedback?.history.size() ?? 0) +
        1;
      AIFeedback.Cycle open = c.feedback?.open();
      api.revising =
        open != null &&
        (c.currentNode == open.target ||
        c.currentNode == c.feedback.producer);
      api.correcting = c.debugging?.latest()?.status == 'Failed';
      api.clarified =
        open?.clarification != null &&
        c.workflow.getNode(c.currentNode).type == 'agent';
      Test.setMock(HttpCalloutMock.class, api);
      AIGitPublicationTest.step(run);
    }
    for (Integer i = 0; i < 3; i++) {
      AIWorkflowDispatcher.claim(run, run);
      AI_Run__c row = AIRunService.state(run);
      String kind = row.Status__c != 'In Progress'
        ? null
        : load(run).workflow.getNode(row.Current_Node_Key__c).type;
      if (
        kind != 'approval' && kind != 'end' && kind != 'start' ||
        !row.Active_Execution_Key__c.startsWith(String.valueOf(run))
      )
        break;
      AIGitPublicationTest.step(run);
    }
  }
  public static Integer clock = 1700;
  public static void play(List<String> actions) {
    play(null, actions);
  }
  private static void play(Id run, List<String> actions) {
    for (String action : actions) {
      clock += 75;
      turn(run, action, clock);
    }
  }
  public static List<String> build(String last) {
    return new List<String>{
      'success',
      'success',
      'success',
      last,
      'prepare',
      'dispatch',
      'success',
      'prepare',
      'dispatch',
      'success'
    };
  }
  public static List<String> quality() {
    return new List<String>{
      'success',
      'success',
      'success',
      'success',
      'prepare',
      'dispatch'
    };
  }
  private static void agent(String key, String role, String prompt) {
    Boolean dev = key == 'developer';
    insert new AI_Agent__c(
      Name = key,
      Agent_Key__c = key,
      Agent_Role__c = role,
      Provider__c = 'OpenAI',
      Is_Active__c = true,
      System_Prompt__c = prompt,
      Output_Format__c = dev ? 'GitHub Change Set' : null,
      Tool_Configuration__c = dev || key == 'qa_engineer'
        ? '["github_read_file","github_get_repository_tree"]'
        : null
    );
  }
  // Every test starts with a validated implementation and a dispatched QA run.
  @TestSetup
  static void setup() {
    seed(GRAPH, null);
  }
  public static void seed(String graph, List<String> remaining) {
    AIWorkflowTest.grant();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      agent('business_analyst', 'Business Analyst', 'BA');
      agent('solution_architect', 'Solution Architect', 'DESIGN');
      agent('developer', 'Developer', 'DEV');
      agent('qa_engineer', 'QA Engineer', 'QA');
      agent('code_reviewer', 'Code Reviewer', 'REVIEW');
      AI_Workflow__c w = AIWorkflowTest.draft();
      w.Definition_JSON__c = graph;
      w.Max_Steps__c = 150;
      AIWorkspaceInspectionTest.begin(w, 'Return one | probe.js | [] | 1');
      clock = 0;
      play(
        new List<String>{ 'success', 'success', 'decide:approve::Approved' }
      );
      play(build('success'));
      play(quality());
      if (remaining != null)
        play(remaining);
      Test.stopTest();
    }
  }
  private static Integer sequence(Id step) {
    return [SELECT Sequence__c FROM AI_Step_Run__c WHERE Id = :step]
      .Sequence__c.intValue();
  }
  private static AI_Step_Run__c stepFor(Id run, String node, Integer skip) {
    return [
      SELECT Id, Status__c, Output__c, Error_Details__c
      FROM AI_Step_Run__c
      WHERE Run__c = :run AND Node_Key__c = :node
      ORDER BY Sequence__c
      LIMIT 1
      OFFSET :skip
    ];
  }

  // Developer passes, QA fails, Developer revises, QA passes, the reviewer
  // blocks, Developer revises again and every dependent check runs again.
  @IsTest
  static void completeLoop() {
    Id run = onlyRun();
    Test.startTest();
    play(new List<String>{ 'failure' });
    play(build('success'));
    play(quality());
    play(new List<String>{ 'success', 'block' });
    play(build('success'));
    play(quality());
    play(new List<String>{ 'success', 'minor' });
    Test.stopTest();
    AIExecutionContext c = load(run);
    AIFeedback.State s = c.feedback;
    Assert.areEqual(
      'Waiting for Approval',
      AIRunService.state(run).Status__c,
      JSON.serialize(s)
    );
    Assert.areEqual(2, s.revisions);
    Assert.areEqual(0, c.debugging.revisions);
    Assert.areEqual(3, c.debugging.history.size());
    AIFeedback.Cycle qa = s.history[0], review = s.history[1];
    Assert.areEqual(qa.firstSequence, sequence(qa.results[0].stepId));
    Assert.areEqual(review.firstSequence, sequence(review.results[0].stepId));
    Assert.areEqual('QA', qa.kind);
    Assert.areEqual('Review', review.kind);
    Assert.areEqual('Resolved', qa.outcome);
    Assert.areEqual('Resolved', review.outcome);
    Assert.areEqual('dev', review.target);
    Assert.areEqual(1, review.defects.size());
    Assert.areEqual(qa.revised.patchVersion, review.previous.patchVersion);
    Assert.areNotEqual(qa.previous.patchVersion, qa.revised.patchVersion);
    Assert.areEqual(c.debugging.verifiedVersion, review.revised.patchVersion);
    Assert.areEqual('Return 5', review.explanation);
    for (AIFeedback.Cycle y : s.history)
      Assert.isTrue(
        y.invalidated.containsKey('verify') &&
          y.invalidated.containsKey('inspect') &&
          !y.invalidated.containsKey('designReview'),
        JSON.serialize(y)
      );
    Assert.isTrue(review.invalidated.containsKey('review'));
    Assert.isTrue(
      AIDebugCycle.read(qa.feedbackVersion, qa.feedbackHash).contains('TC1')
    );
    // History keeps every run, report and decision.
    Assert.areEqual(
      3,
      [
        SELECT COUNT()
        FROM AI_Step_Run__c
        WHERE Run__c = :run AND Node_Key__c = 'verify'
      ]
    );
    AI_Step_Run__c failed = stepFor(run, 'verify', 0);
    Assert.areEqual('Failed', failed.Status__c);
    Assert.areEqual(failed.Id, qa.sourceStep);
    Assert.isTrue(
      AICiGate.view(run, failed.Id, false).contains('unexpected value')
    );
    Assert.areEqual(
      true,
      AIRunMonitoringService.inspect(run, failed.Id).get('superseded')
    );
    Assert.isNull(
      AIRunMonitoringService.inspect(run, c.outputs.get('verify').stepId)
        .get('superseded')
    );
    Map<String, Object> view = (Map<String, Object>) AIRunMonitoringService.detail(
        run,
        true
      )
      .get('feedback');
    Assert.areEqual(1, view.get('remaining'));
    // A typed state would reach the browser without its fields.
    Map<String, Object> state = (Map<String, Object>) view.get('state');
    Assert.isNotNull(
      ((Map<String, Object>) ((List<Object>) state.get('history'))[0])
        .get('results')
    );
    AIFeedback.assertCurrent(c);
    AI_Approval__c gate = pending(run);
    AIApprovalReview dto = AIApprovalController.review(gate.Step_Run__c);
    Assert.areEqual(3, dto.targets.size());
    Assert.areEqual('implementation', dto.targets[0].category);
    Assert.areEqual('developer', dto.targetAgent);
    Assert.areEqual(2, dto.remainingRevisions);
    // Publication evidence is bound to the current implementation only.
    AIGitPublication.State bound = (AIGitPublication.State) JSON.deserialize(
      [
        SELECT Git_State__c
        FROM AI_Approval__c
        WHERE Id = :gate.Id
        WITH SYSTEM_MODE
      ]
      .Git_State__c,
      AIGitPublication.State.class
    );
    Assert.areEqual(1, bound.reviews.size());
    AIFeedback.verifyApproval(bound);
    bound.verifiedPatch = qa.previous.patchVersion;
    rejects(bound, 'STALE_REVIEW');
    bound.verifiedPatch = null;
    AIExecutionContext.NodeOutput stale = (AIExecutionContext.NodeOutput) JSON.deserialize(
      JSON.serialize(
        ((Map<String, Object>) JSON.deserializeUntyped(
            stepFor(run, 'review', 0).Output__c
          ))
          .get('result')
      ),
      AIExecutionContext.NodeOutput.class
    );
    bound.reviews = new Map<String, String>{
      String.valueOf(stale.versionId) => stale.digest
    };
    rejects(bound, 'STALE_REVIEW');
    c.outputs.get('dev').stepId = failed.Id;
    try {
      AIFeedback.assertCurrent(c);
      Assert.fail();
    } catch (AIChangeSet.InvalidException e) {
      Assert.areEqual('STALE_RESULTS', e.getMessage());
    }
    AIWorkflowDispatcher.simulate = true;
    AIApprovalController.decide(
      gate.Step_Run__c,
      gate.Id,
      'approve',
      '',
      null,
      bound.identity
    );
    Assert.areEqual('done', AIRunService.state(run).Current_Node_Key__c);
  }
  private static void rejects(AIGitPublication.State s, String code) {
    try {
      AIFeedback.verifyApproval(s);
      Assert.fail(code);
    } catch (AIChangeSet.InvalidException e) {
      Assert.areEqual(code, e.getMessage());
    }
  }

  @IsTest
  static void humanChanges() {
    Id run = onlyRun();
    Test.startTest();
    play(new List<String>{ 'success', 'minor' });
    Test.stopTest();
    AIWorkflowDispatcher.simulate = true;
    AI_Approval__c gate = pending(run);
    Id reviewed = load(run).outputs.get('dev').stepId;
    // Non-blocking findings stay visible and never start a revision.
    Assert.areEqual(0, load(run).feedback.revisions);
    Assert.isTrue(load(run).getOutput('review').contains('Consider a comment'));
    for (String choice : new List<String>{ 'testing', 'failed' })
      try {
        AIApprovalService.requestChanges(gate.Id, 'Freeze export', choice);
        Assert.fail();
      } catch (AIApprovalService.ApprovalException e) {
        Assert.areEqual(
          'Choose an available target for these changes.',
          e.getMessage()
        );
      }
    AIApprovalController.decide(
      gate.Step_Run__c,
      gate.Id,
      'requestChanges',
      'Freeze export',
      null,
      null
    );
    AIApprovalService.requestChanges(
      gate.Id,
      'Freeze export',
      'implementation'
    );
    try {
      AIApprovalService.requestChanges(gate.Id, 'Freeze export', 'design');
      Assert.fail();
    } catch (AIApprovalService.ApprovalException e) {
      Assert.areEqual('Approval already resolved.', e.getMessage());
    }
    AIExecutionContext c = load(run);
    Assert.areEqual('dev', c.currentNode);
    Assert.areEqual(1, c.feedback.history.size());
    AIFeedback.Cycle y = c.feedback.latest();
    Assert.isFalse(y.automatic);
    Assert.areEqual(0, c.feedback.revisions);
    Assert.areEqual(gate.Id, y.approvalId);
    Assert.areEqual(reviewed, y.invalidated.get('dev'));
    Assert.isTrue(c.outputs.containsKey('designReview'));
    Assert.isNull(c.qa.outcome);
    Assert.isNull(c.debugging.verifiedVersion);
    Assert.isTrue(
      AIDebugCycle.read(y.feedbackVersion, y.feedbackHash)
        .contains('Freeze export')
    );
    AIApprovalReview dto = AIApprovalController.review(gate.Step_Run__c);
    Assert.areEqual('implementation', dto.selectedCategory);
    Assert.areEqual('dev', dto.selectedTarget);
    Assert.areEqual('Freeze export', dto.approval.Comments__c);
    Assert.areEqual(1, AIFeedback.used(c.feedback, 'approve'));
    Assert.areEqual(0, AIFeedback.used(c.feedback, 'designReview'));
  }
  @IsTest
  static void humanDesignChange() {
    Id run = onlyRun();
    Test.startTest();
    play(
      new List<String>{
        'success',
        'success',
        'decide:requestChanges:design:Use a frozen export',
        'success',
        'decide:approve::Approved again'
      }
    );
    play(build('success'));
    Test.stopTest();
    AIExecutionContext c = load(run);
    AIFeedback.Cycle y = c.feedback.latest();
    Assert.areEqual('design', y.target, JSON.serialize(c.feedback));
    Assert.isNotNull(y.deliverable.versionId);
    Assert.areNotEqual(y.prior.stepId, y.deliverable.stepId);
    Assert.isTrue(y.invalidated.containsKey('designReview'));
    Assert.isFalse(y.invalidated.containsKey('ba'));
    Assert.areEqual('Verified', c.debugging.latest().status);
    Assert.areEqual(1, c.debugging.baseline);
    // Monitoring labels start with the revised step, not the deciding gate.
    Assert.areEqual(y.firstSequence, sequence(y.deliverable.stepId));
    Assert.areEqual(
      2,
      [
        SELECT COUNT()
        FROM AI_Approval__c
        WHERE Run__c = :run AND Step_Run__r.Node_Key__c = 'designReview'
      ]
    );
  }
  @IsTest
  static void designEscalation() {
    Id run = onlyRun();
    Test.startTest();
    play(new List<String>{ 'success', 'design', 'success' });
    Test.stopTest();
    AIExecutionContext c = load(run);
    // The earlier approval cannot authorize the revised design.
    AI_Approval__c gate = pending(run);
    Assert.areEqual('designReview', gate.Step_Run__r.Node_Key__c);
    Assert.isFalse(c.outputs.containsKey('designReview'));
    Assert.isFalse(c.outputs.containsKey('dev'));
    AIApprovalReview dto = AIApprovalController.review(gate.Step_Run__c);
    Assert.areEqual('BLOCKING_FEEDBACK', dto.escalation.reason);
    Assert.isFalse(dto.escalation.question);
    Assert.areEqual('review', dto.escalation.source);
    AIWorkflowDispatcher.simulate = true;
    AIApprovalService.requestChanges(
      gate.Id,
      'Clarify the actor',
      'requirement'
    );
    Assert.areEqual('ba', load(run).currentNode);
    Assert.areEqual('Changes requested', load(run).feedback.history[0].outcome);
  }
  @IsTest
  static void developerEscalation() {
    Id run = onlyRun();
    Test.startTest();
    play(
      new List<String>{ 'failure', 'success', 'success', 'success', 'scope' }
    );
    Test.stopTest();
    AIExecutionContext c = load(run);
    Assert.areEqual('design', c.currentNode, JSON.serialize(c.feedback));
    Assert.areEqual(2, c.feedback.revisions);
    Assert.areEqual('Developer escalation', c.feedback.latest().kind);
    Assert.areEqual('Unresolved', settled(c.feedback.history[0]));
    Assert.isTrue(c.feedback.latest().defects[0].contains('Which module'));
  }
  private static String settled(AIFeedback.Cycle y) {
    Assert.isNotNull(y.finished);
    return y.outcome == 'Superseded' ? 'Unresolved' : y.outcome;
  }
  @IsTest
  static void clarification() {
    Id run = onlyRun();
    Test.startTest();
    play(new List<String>{ 'success', 'requirement' });
    Test.stopTest();
    AI_Approval__c gate = pending(run);
    Assert.areEqual('designReview', gate.Step_Run__r.Node_Key__c);
    AIApprovalReview dto = AIApprovalController.review(gate.Step_Run__c);
    Assert.isTrue(dto.escalation.question);
    Assert.areEqual('CLARIFICATION_REQUIRED', dto.escalation.reason);
    AIWorkflowDispatcher.simulate = true;
    try {
      AIApprovalService.approve(gate.Id, null);
      Assert.fail();
    } catch (AIApprovalService.ApprovalException e) {
      Assert.isTrue(e.getMessage().contains('Answer'), e.getMessage());
    }
    AIApprovalService.approve(gate.Id, 'Keep the export numeric');
    AIExecutionContext c = load(run);
    Assert.areEqual('dev', c.currentNode);
    Assert.areEqual(
      'Keep the export numeric',
      c.feedback.latest().clarification
    );
    LLMRequest request = new LLMRequest();
    request.prompt = '';
    request.instructions = '';
    AIFeedback.prompt(c, c.workflow.getNode('dev'), request);
    Assert.isTrue(request.prompt.contains('Keep the export numeric'));
    Assert.isTrue(request.prompt.contains('qaEvidence'));
    Assert.isTrue(request.prompt.contains('validationEvidence'));
  }
  @IsTest
  static void conflict() {
    Test.startTest();
    play(new List<String>{ 'success', 'conflict' });
    Test.stopTest();
    AI_Approval__c gate = pending(onlyRun());
    Assert.areEqual('designReview', gate.Step_Run__r.Node_Key__c);
    Assert.areEqual(
      'CONFLICTING_FEEDBACK',
      AIApprovalController.review(gate.Step_Run__c).escalation.reason
    );
  }
  @IsTest
  static void repeatedDefect() {
    Id run = onlyRun();
    Test.startTest();
    play(new List<String>{ 'failure' });
    play(build('success'));
    play(quality());
    play(new List<String>{ 'failure=3' });
    play(build('success'));
    play(quality());
    play(new List<String>{ 'failure=3' });
    Test.stopTest();
    AIExecutionContext c = load(run);
    Assert.areEqual('Failed', AIRunService.state(run).Status__c);
    Assert.areEqual('REPEATED_FEEDBACK', c.feedback.reason);
    Assert.areEqual(2, c.feedback.revisions);
    Assert.areEqual('Unresolved', c.feedback.history[0].outcome);
    Assert.areEqual('Stopped', c.feedback.history[1].outcome);
    Assert.areEqual(
      'Automatic revision stopped. REPEATED_FEEDBACK. Human review required.',
      ((AI_Run__c) AIRunMonitoringService.detail(run, true).get('run'))
        .Error_Details__c
    );
  }
  @IsTest
  static void identicalImplementation() {
    Id run = onlyRun();
    Test.startTest();
    play(
      new List<String>{ 'failure', 'success', 'success', 'success', 'same' }
    );
    Test.stopTest();
    AIExecutionContext c = load(run);
    Assert.areEqual('Failed', AIRunService.state(run).Status__c);
    Assert.areEqual('REPEATED_CORRECTION', c.feedback.reason);
    Assert.areEqual('Stopped', c.feedback.latest().outcome);
  }
  // Self-correction inside a feedback cycle keeps its own allowance.
  @IsTest
  static void nestedCorrection() {
    Id run = onlyRun();
    List<String> first = build('success');
    first.set(9, 'failure');
    Test.startTest();
    play(new List<String>{ 'failure' });
    play(first);
    play(build('success'));
    Test.stopTest();
    AIExecutionContext c = load(run);
    Assert.areEqual('qa', c.currentNode, JSON.serialize(c.debugging));
    Assert.areEqual(1, c.debugging.revisions);
    Assert.areEqual(1, c.debugging.reopened);
    Assert.areEqual(1, c.feedback.revisions);
    Assert.areEqual(3, c.debugging.history.size());
    Assert.areEqual(
      c.debugging.verifiedVersion,
      c.feedback.latest().revised.patchVersion
    );
  }
  @IsTest
  static void recoveryAndCancellation() {
    Id run = onlyRun();
    Test.startTest();
    play(new List<String>{ 'failure' });
    Test.stopTest();
    AIExecutionContext before = load(run);
    AIWorkflowDispatcher.simulate = true;
    AIRecoveryService.recover(run);
    AIRecoveryService.recover(run);
    AIWorkflowDispatcher.start(run);
    AIWorkflowDispatcher.claim(run, run);
    AIExecutionContext after = load(run);
    Assert.areEqual(1, after.feedback.revisions);
    Assert.areEqual(before.feedback.agentRuns, after.feedback.agentRuns);
    Assert.areEqual(
      2,
      [
        SELECT COUNT()
        FROM AI_Step_Run__c
        WHERE Run__c = :run AND Node_Key__c = 'dev'
      ]
    );
    AICancellationService.cancel(run);
    AIWorkflowDispatcher.claim(run, run);
    Assert.areEqual('Cancelled', AIRunService.state(run).Status__c);
    Assert.areEqual(1, load(run).feedback.history.size());
  }

  private static AINodeResult observe(AIExecutionContext c, String status) {
    c.currentNode = 'verify';
    c.ci.execution = new AIWorkspaceInspection.Result();
    c.ci.execution.errorCode = 'VALIDATION_FAILED';
    c.ci.execution.validation = new AIWorkspaceValidation.Evidence();
    AIWorkspaceValidation.Operation op = new AIWorkspaceValidation.Operation();
    op.operation = 'qa1';
    op.status = status;
    op.exitCode = status == 'failed' ? 1 : null;
    op.stdout = '2';
    op.stderr = '';
    op.truncated = false;
    c.ci.execution.validation.operations = new List<AIWorkspaceValidation.Operation>{
      op
    };
    c.qa.outcome = 'Failed';
    c.qa.assessment.cases[0].defect = 'Wrong value';
    c.qa.assessment.cases[0].actual = '2';
    AINodeResult r = AINodeResult.failure('Independent QA Failed.', true);
    r.output.stepId = c.outputs.get('dev').stepId;
    return r;
  }
  private static void stops(
    AIExecutionContext c,
    AINodeResult r,
    String reason
  ) {
    AIFeedback.record(c, r, false);
    Assert.areEqual(reason, c.feedback.reason);
    Assert.isTrue(r.fatal);
    Assert.isNull(r.nextNode);
    Assert.areEqual(0, c.feedback.history.size());
    Assert.isTrue(c.outputs.containsKey('dev'));
  }
  @IsTest
  static void limits() {
    Id run = onlyRun();
    // Infrastructure and unsupported results are never implementation defects.
    for (
      String status : new List<String>{
        'timeout',
        'unsupported',
        'skipped',
        'infrastructure'
      }
    ) {
      AIExecutionContext c = load(run);
      stops(c, observe(c, status), 'QA_NOT_ROUTABLE_' + status.toUpperCase());
    }
    AIExecutionContext c = load(run);
    AINodeResult r = observe(c, 'failed');
    c.ci.execution.validation.operations[0].stderr = 'Cannot find module x';
    stops(c, r, 'QA_NOT_ROUTABLE_MISSING_DEPENDENCY_OR_CONFIGURATION');
    c = load(run);
    r = observe(c, 'failed');
    c.qa.outcome = 'Blocked';
    stops(c, r, 'QA_BLOCKED');
    c = load(run);
    r = observe(c, 'failed');
    c.feedback.revisions = 3;
    stops(c, r, 'REVISION_LIMIT');
    c = load(run);
    r = observe(c, 'failed');
    c.feedback.agentRuns = 23;
    stops(c, r, 'EXECUTION_BUDGET');
    c = load(run);
    r = observe(c, 'failed');
    c.feedback.externalRuns = 18;
    stops(c, r, 'EXECUTION_BUDGET');
    c = load(run);
    r = observe(c, 'failed');
    c.totalTokens = c.maxTokens;
    stops(c, r, 'EXECUTION_BUDGET');
    c = load(run);
    r = observe(c, 'failed');
    c.sequence = 146;
    stops(c, r, 'STEP_LIMIT');
    // A cancelled run records the reason and never routes.
    c = load(run);
    r = observe(c, 'failed');
    AIFeedback.record(c, r, true);
    Assert.areEqual('CANCELLED', c.feedback.reason);
    Assert.areEqual(0, c.feedback.history.size());
    // An unavailable target pauses at the nearest completed approval.
    c = load(run);
    r = observe(c, 'failed');
    c.outputs.get('dev').outcome = 'failure';
    AIFeedback.record(c, r, false);
    Assert.areEqual('INVALID_TARGET', c.feedback.latest().reason);
    Assert.areEqual('designReview', r.nextNode);
    Assert.isFalse(r.fatal);
    c = load(run);
    r = observe(c, 'failed');
    c.outputs.get('dev').outcome = 'failure';
    c.outputs.get('designReview').outcome = 'pending';
    stops(c, r, 'INVALID_TARGET');
    // The cumulative budget also blocks a new agent or external execution.
    c = load(run);
    c.feedback.agentRuns = 24;
    c.feedback.externalRuns = 20;
    c.currentNode = 'review';
    Assert.areEqual(
      'EXECUTION_BUDGET',
      AIOrchestrationEngine.evaluate(c).metadata.get('errorCode')
    );
    try {
      AIFeedback.charge(c, true);
      Assert.fail();
    } catch (AIChangeSet.InvalidException e) {
      Assert.areEqual('EXECUTION_BUDGET', e.getMessage());
    }
    Assert.areEqual(3, load(run).feedback.externalRuns);
  }
  @IsTest
  static void requiredCheckAndRetest() {
    AIExecutionContext c = load(onlyRun());
    AINodeResult r = observe(c, 'failed');
    AIWorkspaceValidation.Operation op = new AIWorkspaceValidation.Operation();
    op.operation = 'syntax';
    op.status = 'failed';
    op.exitCode = 1;
    op.stdout = '';
    op.stderr = 'probe.js: unexpected token';
    op.truncated = false;
    c.ci.execution.validation.operations.add(op);
    c.qa.assessment.cases[0].supplemental = true;
    c.qa.assessment.cases[0].inputJson = '[-1]';
    AIFeedback.record(c, r, false);
    Assert.areEqual('dev', r.nextNode);
    Assert.areEqual(2, c.feedback.latest().defects.size());
    // Failed additional cases are added to the next plan if QA drops them.
    c.outputs.put('dev', load(c.runId).outputs.get('dev'));
    AIQualityGate.Assessment a = new AIQualityGate.Assessment();
    AIQualityGate.generate(c, a, AIQualityGateTest.plan());
    Assert.areEqual(2, a.cases.size());
    Assert.areEqual('[-1]', a.cases[1].inputJson);
    Assert.areEqual('TC2', a.cases[1].caseId);
  }
  @IsTest
  static void reviewContract() {
    Assert.areEqual(
      'agentops_review_v1',
      AIFeedback.responseFormat().get('name')
    );
    AIFeedback.parse(review('block'));
    for (
      String bad : new List<String>{
        '',
        'Looks good',
        review('block').replace('"blocking":true', '"blocking":null'),
        review('block').replace('Mutable export', ''),
        review('block').replace('"implementation"', '"release"'),
        review('block').replace('"Major"', '"Huge"'),
        review('block').replace('"summary"', '"evaluated":{},"summary"'),
        review('minor').replace('Consider a comment', 'x'.repeat(2001))
      }
    )
      try {
        AIFeedback.parse(bad);
        Assert.fail(bad);
      } catch (AIChangeSet.InvalidException e) {
        Assert.areEqual('REVIEW_INVALID', e.getMessage());
      }
  }
  // Text-only workflows use the same routing and reject an unchanged revision.
  @IsTest
  static void textWorkflow() {
    AI_Workflow__c w = AIWorkflowTest.draft();
    w.Definition_JSON__c = TEXT_GRAPH;
    w.Workflow_Key__c = 'TEXT';
    w.Developer_Key__c = 'TEXT_V1';
    insert w;
    AIWorkflowValidator.Result checked = AIWorkflowService.publish(w.Id);
    Assert.isTrue(checked.isValid, JSON.serialize(checked));
    AI_Requirement__c q = new AI_Requirement__c(
      Name = 'Text',
      Description__c = 'Draft',
      Workflow__c = w.Id
    );
    insert q;
    Id run = AIRunService.initialize(q.Id);
    AIWorkflowDispatcher.simulate = true;
    AIWorkflowDispatcher.start(run);
    AIWorkflowDispatcher.claim(run, run);
    AIGitPublicationTest.step(run);
    AIWorkflowDispatcher.claim(run, run);
    Test.startTest();
    play(run, new List<String>{ 'same', 'block', 'success', 'block' });
    Test.stopTest();
    AIExecutionContext c = load(run);
    Assert.areEqual('REPEATED_FEEDBACK', c.feedback.reason);
    Assert.areEqual(1, c.feedback.revisions);
    Assert.areEqual('Failed', AIRunService.state(run).Status__c);
    AINodeResult r = new AINodeResult('success');
    c.currentNode = 'draft';
    c.feedback.latest().finished = null;
    c.feedback.latest().deliverable = null;
    r.output.text = 'DESIGN result 0';
    AIFeedback.prepare(c, r);
    Assert.areEqual('IDENTICAL_REVISION', r.metadata.get('errorCode'));
    Assert.isTrue(r.fatal);
  }
  @IsTest
  static void configuration() {
    AI_Workflow__c w = AIWorkflowTest.draft();
    w.Max_Steps__c = 150;
    w.Definition_JSON__c = GRAPH;
    Assert.isTrue(
      AIWorkflowValidator.validate(w).isValid,
      JSON.serialize(AIWorkflowValidator.validate(w).errors)
    );
    String verify = '"validation":"syntax","feedbackTargets":{"implementation":"dev"}';
    for (
      String bad : new List<String>{
        GRAPH.replace('"maxFeedbackCycles":3', '"maxFeedbackCycles":0'),
        GRAPH.replace('"maxFeedbackCycles":3', '"maxAgentRuns":"many"'),
        GRAPH.replace('"maxRevisions":2', '"maxRevisions":11'),
        GRAPH.replace('"maxRevisions":2', '"allowRevision":true'),
        GRAPH.replace(verify, '"validation":"syntax","feedbackTargets":{}'),
        GRAPH.replace(verify, verify.replace('"dev"', '"missing"')),
        GRAPH.replace(verify, verify.replace('"dev"', '"design"')),
        GRAPH.replace(verify, verify.replace('implementation', 'design')),
        GRAPH.replace(verify, verify.replace('implementation', 'deploy')),
        GRAPH.replace(
          '"config":{"feedbackTargets":{"design":"design"}}',
          '"config":{"feedbackTargets":{"design":"review"}}'
        ),
        GRAPH.replace(
          '"config":{"feedbackTargets":{"design":"design"}}',
          '"config":{"feedbackTargets":{"implementation":"dev"}}'
        ),
        // Removing the design approval would skip a renewed decision.
        GRAPH.replace('"success":"designReview"', '"success":"dev"')
      }
    ) {
      w.Definition_JSON__c = bad;
      Assert.isFalse(AIWorkflowValidator.validate(w).isValid, bad);
    }
    w.Definition_JSON__c = GRAPH;
    w.Max_Steps__c = 20;
    Assert.isFalse(AIWorkflowValidator.validate(w).isValid);
    // Workflows without the setting keep their behavior and cannot set limits.
    AIWorkflowDefinition d = AIWorkflowParser.parse(TEXT_GRAPH);
    d.getNode('review').config.clear();
    Assert.isNull(AIFeedback.configure(d));
    d.getNode('start').config.put('maxFeedbackCycles', 2);
    try {
      AIFeedback.configure(d);
      Assert.fail();
    } catch (AIChangeSet.InvalidException e) {
      Assert.areEqual('FEEDBACK_POLICY', e.getMessage());
    }
  }
}
