// Runs lint and component tests on proposed code before a person approves it.
// Problems go back to the Developer a few times. The result never stops a build:
// the approval page shows it, and the pull request checks run again later.
public with sharing class AIPrecheck {
  public static final String PASSED = 'Tests passed',
    FAILED = 'Tests failed',
    NOT_RUN = 'Tests not run';
  // Without an answer from GitHub after this time, the build goes on.
  private static final Integer MINUTES = 10;
  public class State {
    public AICiConfig.Policy policy;
    public Integer repairs = 0;
    public Boolean returning = false;
    // Result of the latest check and, if it did not run, the reason.
    public String status, detail;
    public String problems;
  }
  public static Boolean enabled(AIWorkflowDefinition.Node n) {
    return n?.type == 'runAutomatedTests' && n.config.containsKey('repairs');
  }
  public static String source(AIWorkflowDefinition.Node n) {
    return (String) n.config.get('changeSetSourceNodeId');
  }
  public static void configure(
    AIWorkflowDefinition d,
    AIWorkflowDefinition.Node n
  ) {
    Map<String, Object> cfg = n.config;
    Object repairs = cfg.get('repairs');
    AIChangeSet.check(
      cfg.size() == 6 &&
        cfg.get('inspect') == true &&
        cfg.get('mode') == 'DISPATCH_WORKFLOW' &&
        cfg.get('correlation') == true &&
        cfg.get('validation') instanceof String &&
        cfg.get('changeSetSourceNodeId') instanceof String &&
        repairs instanceof Integer &&
        (Integer) repairs >= 0 &&
        (Integer) repairs <= 3,
      'PRECHECK_POLICY'
    );
    AIWorkflowDefinition.Node developer = d.getNode(source(n));
    AIChangeSet.check(
      developer?.type == 'agent' &&
        developer.transitions.get('success') == n.id,
      'PRECHECK_POLICY'
    );
    AIWorkspaceValidation.selected((String) cfg.get('validation'));
  }
  // Steps that corrections can add. A person can ask for new versions too.
  public static Integer cost(
    AIWorkflowDefinition d,
    AIWorkflowDefinition.Node n
  ) {
    Integer versions = 1;
    for (AIWorkflowDefinition.Node gate : d.nodes)
      if (
        gate.type == 'approval' &&
        gate.config.get('changeSetSourceNodeId') == source(n)
      )
        versions += AIApprovalNodeHandler.revisionLimit(gate);
    return 2 * (Integer) n.config.get('repairs') * versions;
  }
  public static Integer minutes(
    AIWorkflowDefinition.Node n,
    AICiConfig.Policy policy
  ) {
    return enabled(n) ? Math.min(MINUTES, policy.minutes) : policy.minutes;
  }

  // Turns every end of the check into a result that the build can go on with.
  public static AINodeResult conclude(
    AIExecutionContext c,
    AIWorkflowDefinition.Node n,
    AINodeResult checked
  ) {
    if (checked?.checkpoint == true)
      return checked;
    State s = c.precheck;
    AICiGate.Report report = c.ci ?? new AICiGate.Report();
    List<AIWorkspaceValidation.Operation> ops = report.execution
      ?.validation
      ?.operations;
    s.detail = null;
    if (ops != null && checked?.status == 'Completed')
      s.status = PASSED;
    else if (ops != null && report.problem == 'VALIDATION_FAILED')
      s.status = FAILED;
    else {
      s.status = NOT_RUN;
      s.detail = c.fix == null
        ? reason(report.problem)
        : 'Corrections are tested on the pull request.';
    }
    String problems = s.status == FAILED
      ? AIChangeSet.hash(JSON.serialize(lines(ops, true)))
      : null;
    // The same problems again mean that the Developer could not solve them.
    s.returning =
      s.status == FAILED &&
      s.repairs < (Integer) n.config.get('repairs') &&
      problems != s.problems &&
      c.sequence + 3 < c.maxSteps;
    s.problems = problems;
    AINodeResult result = new AINodeResult('success');
    result.output.text = JSON.serialize(report);
    result.output.proposalHash = AIChangeSet.hash(result.output.text);
    result.metadata.put('precheck', s.status);
    return result;
  }
  // Called after the step is saved. Opens the next version if one is needed.
  public static void record(AIExecutionContext c, AINodeResult r) {
    AIWorkflowDefinition.Node n = c.workflow.getNode(c.currentNode);
    if (!enabled(n))
      return;
    c.ci = null;
    State s = c.precheck;
    if (!s.returning) {
      s.repairs = 0;
      s.problems = null;
      return;
    }
    s.returning = false;
    s.repairs++;
    AIExecutionContext.Revision next = new AIExecutionContext.Revision();
    next.gateId = n.id;
    next.targetId = source(n);
    next.prior = c.outputs.get(next.targetId);
    // Only revisions that a person asks for count against the limit.
    next.ordinal = next.prior.revisionNumber ?? 0;
    next.feedback =
      'The application ran these checks on your proposed files. Correct every problem. Never remove, skip or weaken a test to make it pass. Change a test only if the test itself is wrong.\n' +
      brief(c.getOutput(n.id));
    c.outputs.remove(next.targetId);
    c.outputs.remove(n.id);
    c.revision = next;
    r.nextNode = next.targetId;
  }

  // Short text for agents and for the correction.
  public static String brief(String raw) {
    AICiGate.Report report = (AICiGate.Report) JSON.deserialize(
      raw,
      AICiGate.Report.class
    );
    List<AIWorkspaceValidation.Operation> ops = report.execution
      ?.validation
      ?.operations;
    return ops == null
      ? 'Lint and component tests did not run.'
      : 'Results of the checks on the proposed files:\n' +
        String.join(lines(ops, false), '\n');
  }
  private static List<String> lines(
    List<AIWorkspaceValidation.Operation> ops,
    Boolean onlyFailed
  ) {
    List<String> result = new List<String>();
    for (AIWorkspaceValidation.Operation op : ops)
      if (!onlyFailed || op.status != 'passed')
        result.add(
          (op.operation == 'unit' ? 'component tests' : op.operation) +
            ' ' +
            op.status +
            (String.isBlank(text(op)) ? '' : ': ' + text(op))
        );
    return result;
  }
  public static String text(AIWorkspaceValidation.Operation op) {
    return (String.isBlank(op.stdout) ? op.stderr : op.stdout)?.trim();
  }
  private static String reason(String code) {
    if (code == 'CI_TIMEOUT')
      return 'GitHub did not finish in time.';
    if (code == 'CI_WORKFLOW_CHANGED' || code == 'CI_POLICY_CHANGED')
      return 'The test workflow changed. An administrator has to save the testing policy again.';
    if (code == 'VALIDATION_INCOMPLETE')
      return 'This project has no lint or test command.';
    if (code == 'VALIDATION_PATCH_SIZE' || code == 'CI_SOURCE_REJECTED')
      return 'The change is too large for this check.';
    return 'GitHub could not run them (' + (code ?? 'no reason given') + ').';
  }
}
