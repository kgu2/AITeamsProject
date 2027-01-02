@IsTest
private class AIPrecheckTest {
  private static final String CHECKS = '"validation":"syntax,unit","repairs":1';
  @TestSetup
  static void setup() {
    AIWorkspaceInspectionTest.checks = CHECKS;
    AIWorkspaceInspectionTest.seed(true, true);
  }
  private static Id runId() {
    return [SELECT Id FROM AI_Run__c LIMIT 1].Id;
  }
  private static AIExecutionContext load() {
    return AIExecutionContext.load(AIRunService.state(runId()));
  }
  private static AIExecutionContext exercise(String mode) {
    Id run = runId();
    Test.startTest();
    AIWorkspaceInspectionTest.advance(run, 'prepare', 0);
    AIWorkspaceInspectionTest.advance(run, 'dispatch', 0);
    AIWorkspaceInspectionTest.advance(run, 'success', 70);
    AIWorkspaceInspectionTest.advance(run, 'prepare', 72);
    AIWorkspaceInspectionTest.advance(run, 'dispatch', 73);
    AIWorkspaceInspectionTest.advance(run, mode, 150);
    Test.stopTest();
    return load();
  }
  private static AI_Step_Run__c checkStep() {
    return [
      SELECT Id, Status__c, Outcome__c
      FROM AI_Step_Run__c
      WHERE Node_Key__c = 'inspect'
    ];
  }

  @IsTest
  static void passes() {
    AIExecutionContext c = exercise('success');
    Assert.areEqual('done', c.currentNode);
    Assert.areEqual(AIPrecheck.PASSED, c.precheck.status);
    Assert.isNull(c.ci, 'The pull request checks start with a clean state.');
    AI_Step_Run__c step = checkStep();
    Assert.areEqual('Completed', step.Status__c);
    Assert.areEqual(AIPrecheck.PASSED, step.Outcome__c);
    Assert.isTrue(
      AICiGate.view(c.runId, step.Id, false).contains('"validation"')
    );
    Assert.isTrue(
      AIPrecheck.brief(c.getOutput('inspect'))
        .contains('component tests passed: checked')
    );
  }
  @IsTest
  static void failureReturnsToTheDeveloper() {
    AIExecutionContext c = exercise('failure');
    Assert.areEqual('dev', c.currentNode);
    Assert.areEqual(AIPrecheck.FAILED, checkStep().Outcome__c);
    Assert.areEqual(1, c.precheck.repairs);
    Assert.isFalse(c.outputs.containsKey('dev'));
    Assert.isFalse(c.outputs.containsKey('inspect'));
    Assert.isNotNull(c.previousDeliverable());
    Assert.isTrue(
      c.revision.feedback.contains('component tests failed'),
      c.revision.feedback
    );
    // A correction by the application uses no revision of the approver.
    Assert.areEqual(0, c.revision.ordinal);
    Assert.areEqual('dev', AITransitionService.current(c).id);
  }
  @IsTest
  static void unconfirmedResultDoesNotStopTheBuild() {
    AIExecutionContext c = exercise('wrongHash');
    Assert.areEqual('done', c.currentNode);
    Assert.areEqual(AIPrecheck.NOT_RUN, c.precheck.status);
    Assert.isTrue(c.precheck.detail.contains('VALIDATION_MISMATCH'));
    Assert.areEqual('In Progress', AIRunService.state(c.runId).Status__c);
  }

  private static AICiGate.Report report(String error) {
    AICiGate.Report r = new AICiGate.Report();
    r.problem = 'VALIDATION_FAILED';
    AIWorkspaceValidation.Operation op = new AIWorkspaceValidation.Operation();
    op.operation = 'unit';
    op.status = 'failed';
    op.stdout = error;
    r.execution = new AIWorkspaceInspection.Result();
    r.execution.validation = new AIWorkspaceValidation.Evidence();
    r.execution.validation.operations = new List<AIWorkspaceValidation.Operation>{
      op
    };
    return r;
  }
  private static AIExecutionContext waiting(Integer repairs) {
    AIExecutionContext c = load();
    c.currentNode = 'inspect';
    c.workflow.getNode('inspect').config.put('repairs', repairs);
    return c;
  }
  private static Boolean returns(AIExecutionContext c, String error) {
    c.ci = report(error);
    AINodeResult r = AIPrecheck.conclude(
      c,
      c.workflow.getNode('inspect'),
      AINodeResult.failure('VALIDATION_FAILED', true)
    );
    Assert.areEqual('success', r.outcome);
    Assert.areEqual(AIPrecheck.FAILED, c.precheck.status);
    Boolean again = c.precheck.returning;
    if (again)
      c.precheck.repairs++;
    return again;
  }
  @IsTest
  static void correctionsAreLimited() {
    AIExecutionContext c = waiting(2);
    Assert.isTrue(returns(c, 'first'));
    Assert.isFalse(returns(c, 'first'), 'The same problem again');
    c.precheck.repairs = 1;
    Assert.isTrue(returns(c, 'second'));
    Assert.isFalse(returns(c, 'third'), 'Limit reached');
    Assert.isFalse(returns(waiting(0), 'first'));
  }
  @IsTest
  static void correctionsOfAPullRequestAreNotCheckedTwice() {
    AIExecutionContext c = waiting(2);
    c.fix = new AIRemediation.State();
    c.ci = null;
    AINodeResult r = new AIGitAction()
      .execute(c, c.workflow.getNode('inspect'));
    Assert.areEqual('success', r.outcome);
    Assert.areEqual(AIPrecheck.NOT_RUN, c.precheck.status);
    Assert.isTrue(AIPrecheck.brief(r.output.text).contains('did not run'));
  }
  @IsTest
  static void anUnexpectedErrorDoesNotStopTheBuild() {
    AIExecutionContext c = waiting(2);
    c.ci = null;
    // Without a claim the check cannot start.
    AINodeResult r = new AIGitAction()
      .execute(c, c.workflow.getNode('inspect'));
    Assert.areEqual('success', r.outcome);
    Assert.isFalse(r.fatal);
    Assert.areEqual(AIPrecheck.NOT_RUN, c.precheck.status);
  }
  @IsTest
  static void rejectsInvalidSettings() {
    for (Object value : new List<Object>{ -1, 4, '2', true }) {
      AIWorkflowDefinition d = load().workflow;
      d.getNode('inspect').config.put('repairs', value);
      try {
        AICiConfig.sources(d, d.getNode('inspect'));
        Assert.fail('Accepted ' + value);
      } catch (AIChangeSet.InvalidException e) {
        Assert.areEqual('PRECHECK_POLICY', e.getMessage());
      }
    }
  }
  @IsTest
  static void approvalShowsTheResultAndKeepsItsChain() {
    AIExecutionContext c = load();
    AIWorkflowDefinition.Node gate = new AIWorkflowDefinition.Node();
    gate.id = 'gate';
    gate.type = 'approval';
    gate.config = new Map<String, Object>{
      'changeSetSourceNodeId' => 'dev',
      'allowRevision' => true,
      'maxRevisions' => 2,
      'revisionTargetNodeId' => 'dev'
    };
    gate.transitions = new Map<String, String>{ 'approved' => 'done' };
    c.workflow.nodes.add(gate);
    AIWorkflowDefinition.Node check = c.workflow.getNode('inspect');
    check.transitions.put('success', 'gate');
    List<AIWorkflowDefinition.Node> path = AIApprovalNodeHandler.revisionPath(
      c.workflow,
      gate
    );
    Assert.areEqual(2, path.size());
    Assert.areEqual('dev', path[0].id);
    Assert.areEqual('inspect', path[1].id);
    // One correction for the first version and each of two requested versions.
    Assert.areEqual(6, AIPrecheck.cost(c.workflow, check));
  }
}
