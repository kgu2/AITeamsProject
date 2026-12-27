public class AIEndNodeHandler implements AINodeHandler {
  public AINodeResult execute(
    AIExecutionContext ctx,
    AIWorkflowDefinition.Node node
  ) {
    if (
      !new Set<String>{ 'Completed', 'Failed' }.contains(node.outcome) ||
      !node.transitions.isEmpty()
    )
      throw new AIExecutionContext.ExecutionException(
        'Invalid terminal outcome.'
      );
    AINodeResult result = new AINodeResult(node.outcome);
    result.terminal = true;
    return result;
  }
}
