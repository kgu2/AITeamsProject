public class AIStartNodeHandler implements AINodeHandler {
  public AINodeResult execute(
    AIExecutionContext ctx,
    AIWorkflowDefinition.Node node
  ) {
    if (
      ctx.runId == null ||
      ctx.requirement == null ||
      ctx.agents == null ||
      ctx.sequence != 0 ||
      !node.id.equals(ctx.workflow.startNode)
    )
      throw new AIExecutionContext.ExecutionException('Invalid start state.');
    return new AINodeResult('success');
  }
}
