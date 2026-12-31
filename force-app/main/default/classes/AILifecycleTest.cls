// One run through the whole Sprint 7 lifecycle, with fixed model and GitHub
// responses. Every failure and decision is staged, so routing is deterministic.
@IsTest
private class AILifecycleTest {
  // Requirement, analysis, design, human design approval, implementation, failed
  // QA, a revision that fails validation, a self-correction and a new QA run.
  @TestSetup
  static void setup() {
    List<String> steps = new List<String>{ 'failure' };
    List<String> broken = AIFeedbackTest.build('success');
    broken.set(9, 'failure');
    steps.addAll(broken);
    steps.addAll(AIFeedbackTest.build('success'));
    steps.addAll(AIFeedbackTest.quality());
    AIFeedbackTest.seed(AIPublicationGateTest.graph(), steps);
  }
  private static List<String> revision() {
    List<String> steps = AIFeedbackTest.build('success');
    steps.addAll(AIFeedbackTest.quality());
    steps.addAll(new List<String>{ 'success', 'minor' });
    return steps;
  }
  @IsTest
  static void requirementToPullRequest() {
    Id run = [SELECT Id FROM AI_Run__c].Id;
    AIFeedbackTest.clock = 3600;
    Test.startTest();
    // The reviewer blocks, then a human asks the Developer for one more change.
    AIFeedbackTest.play(new List<String>{ 'success', 'block' });
    AIFeedbackTest.play(revision());
    AIFeedbackTest.play(
      new List<String>{
        'decide:requestChanges:implementation:Clarify the value'
      }
    );
    AIFeedbackTest.play(revision());
    AIFeedbackTest.play(new List<String>{ 'decide:approve::Checked' });
    for (Integer i = 0; i < 7; i++)
      AIPublicationGateTest.go(null, 'In Progress');
    AIPublicationGateTest.go(null, 'Completed');
    Test.stopTest();

    AI_Run__c row = [
      SELECT Status__c, Requirement__r.Status__c
      FROM AI_Run__c
      WHERE Id = :run
    ];
    Assert.areEqual('Completed', row.Status__c);
    Assert.areEqual('Completed', row.Requirement__r.Status__c);

    // Each revision repeats every dependent step and nothing before it.
    List<String> order = new List<String>();
    for (AI_Step_Run__c s : [
      SELECT Id, Node_Key__c, Node_Type__c
      FROM AI_Step_Run__c
      WHERE Run__c = :run
      ORDER BY Sequence__c, Attempt_Number__c
    ])
      if (s.Node_Type__c != 'start' && s.Node_Type__c != 'end')
        order.add(s.Node_Key__c);
    Assert.areEqual(
      'ba,design,designReview,dev,inspect,qa,verify,' + // QA fails
        'dev,inspect,' + // validation fails
        'dev,inspect,qa,verify,review,' + // review blocks
        'dev,inspect,qa,verify,review,approve,' + // human requests changes
        'dev,inspect,qa,verify,review,approve,publish,pull',
      String.join(order, ',')
    );

    AIExecutionContext c = AIExecutionContext.load(AIRunService.state(run));
    List<String> cycles = new List<String>();
    for (AIFeedback.Cycle y : c.feedback.history)
      cycles.add(y.kind + '>' + y.target + ':' + y.outcome);
    Assert.areEqual(3, cycles.size(), String.join(cycles, ','));
    Assert.areEqual('QA>dev:Resolved', cycles[0]);
    Assert.areEqual('Review>dev:Resolved', cycles[1]);
    Assert.areEqual('Human approval>dev:Approved', cycles[2]);
    Assert.areEqual(2, c.feedback.revisions);
    Assert.areEqual(5, c.debugging.history.size());
    Set<String> patches = new Set<String>();
    for (AIDebugCycle.Attempt a : c.debugging.history)
      patches.add(a.patchHash);
    Assert.areEqual(5, patches.size());

    // Only the last implementation was approved and published.
    AIGitPublication.State done;
    List<String> decisions = new List<String>();
    List<AI_Approval__c> gates = [
      SELECT Status__c, Git_State__c, Step_Run__r.Node_Key__c
      FROM AI_Approval__c
      WHERE Run__c = :run
      WITH SYSTEM_MODE
      ORDER BY Step_Run__r.Sequence__c
    ];
    for (AI_Approval__c a : gates) {
      decisions.add(a.Step_Run__r.Node_Key__c + ':' + a.Status__c);
      if (a.Git_State__c == null)
        continue;
      AIGitPublication.State s = (AIGitPublication.State) JSON.deserialize(
        a.Git_State__c,
        AIGitPublication.State.class
      );
      if (a.Status__c != 'Approved') {
        Assert.isNull(s.revision);
        Assert.areNotEqual(c.debugging.verifiedVersion, s.verifiedPatch);
      } else
        done = s;
    }
    Assert.areEqual(
      'designReview:Approved,approve:Changes Requested,approve:Approved',
      String.join(decisions, ',')
    );
    Assert.areEqual('Verified', done.phase);
    Assert.areEqual(5, done.attempt);
    Assert.areEqual(c.debugging.verifiedVersion, done.verifiedPatch);
    Assert.areEqual(c.outputs.get('dev').versionId, done.version);
    Assert.areEqual(done.expectedTree, done.tree);
    List<AIPublicationGate.Outcome> results = AIPublicationGateTest.results();
    Assert.areEqual('Pull request open', results[1].status);
    Assert.areEqual(done.version, results[1].changeSetVersion);
    Assert.isFalse(results[1].merged);
    Map<String, Object> shown = (Map<String, Object>) AIRunMonitoringService.detail(
        run,
        true
      )
      .get('publication');
    Assert.areEqual('Pull request open', shown.get('status'));
    Assert.areEqual(7, shown.get('number'));
    Assert.areEqual(done.revision, shown.get('commit'));
    Assert.isNotNull(shown.get('pullStatus'));
  }
}
