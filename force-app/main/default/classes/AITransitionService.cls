public class AITransitionService {
  public static AIWorkflowDefinition.Node current(AIExecutionContext c) {
    if (
      c.sequence < 0 ||
      c.sequence >= c.maxSteps ||
      c.totalTokens > c.maxTokens ||
      c.outputs.containsKey(c.currentNode)
    )
      throw new AIExecutionContext.ExecutionException(
        'Execution limit or repeated node.'
      );
    AIWorkflowDefinition.Node n = c.workflow.getNode(c.currentNode);
    if (n == null || (c.sequence == 0) != (n.type == 'start'))
      throw new AIExecutionContext.ExecutionException('Invalid current node.');
    AIWorkflowDefinition.Node gate = c.workflow.getNode(c.revision?.gateId);
    if (
      c.revision != null &&
      (n.type != 'agent' ||
      !n.id.equals(c.revision.targetId) ||
      !n.id.equals(
        AIPrecheck.enabled(gate)
          ? AIPrecheck.source(gate)
          : AIApprovalNodeHandler.revisionTarget(c.workflow, gate).id
      ) ||
      c.revision.prior?.stepId == null)
    )
      throw new AIExecutionContext.ExecutionException(
        'Invalid revision execution.'
      );
    return n;
  }
  public static String resolve(
    AIExecutionContext c,
    AIWorkflowDefinition.Node n,
    AINodeResult r
  ) {
    if (
      !n.id.equals(c.currentNode) ||
      r.waiting ||
      r.terminal != (n.type == 'end')
    )
      throw new AIExecutionContext.ExecutionException('Invalid node result.');
    if (r.terminal)
      return null;
    String target = n.transitions.get(r.outcome);
    if (
      String.isBlank(target) ||
      c.workflow.getNode(target) == null ||
      c.outputs.containsKey(target) ||
      n.id.equals(target)
    )
      throw new AIExecutionContext.ExecutionException(
        'Missing or invalid transition.'
      );
    if (c.sequence + 1 >= c.maxSteps)
      throw new AIExecutionContext.ExecutionException('Step limit reached.');
    return target;
  }
}
