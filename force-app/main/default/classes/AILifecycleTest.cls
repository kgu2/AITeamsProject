// One run from the requirement to the pull request, with fixed model and GitHub
// responses. Every failure and decision is staged, so routing is deterministic.
@IsTest
private class AILifecycleTest {
  // Requirement, analysis, design, human design approval, implementation, a
  // blocking review and a revision that fails its tests before it passes.
  @TestSetup
  static void setup() {
    List<String> steps = new List<String>{ 'block' };
    steps.addAll(AIFeedbackTest.build('failure'));
    steps.addAll(AIFeedbackTest.tested());
    steps.add('minor');
    AIFeedbackTest.seed(AIPublicationGateTest.graph(), steps);
  }
  @IsTest
  static void requirementToPullRequest() {
    Id run = [SELECT Id FROM AI_Run__c].Id;
    AIFeedbackTest.clock = 3600;
    Test.startTest();
    // A human asks the Developer for one more change, then approves.
    AIFeedbackTest.play(
      new List<String>{
        'decide:requestChanges:implementation:Clarify the value'
      }
    );
    AIFeedbackTest.play(AIFeedbackTest.tested());
    AIFeedbackTest.play(new List<String>{ 'minor', 'decide:approve::Checked' });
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
      'ba,design,designReview,dev,inspect,qa,review,' + // review blocks
        'dev,inspect,' + // tests fail
        'dev,inspect,qa,review,approve,' + // human requests changes
        'dev,inspect,qa,review,approve,publish,pull',
      String.join(order, ',')
    );

    AIExecutionContext c = AIExecutionContext.load(AIRunService.state(run));
    List<String> cycles = new List<String>();
    for (AIFeedback.Cycle y : c.feedback.history)
      cycles.add(y.kind + '>' + y.target + ':' + y.outcome);
    Assert.areEqual(
      'Review>dev:Resolved,Human approval>dev:Approved',
      String.join(cycles, ',')
    );
    Assert.areEqual(1, c.feedback.revisions);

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
        Assert.areNotEqual(c.outputs.get('dev').versionId, s.version);
      } else
        done = s;
    }
    Assert.areEqual(
      'designReview:Approved,approve:Changes Requested,approve:Approved',
      String.join(decisions, ',')
    );
    Assert.areEqual('Verified', done.phase);
    Assert.areEqual(c.outputs.get('dev').versionId, done.version);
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
