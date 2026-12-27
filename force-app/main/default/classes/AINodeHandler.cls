public interface AINodeHandler {
  AINodeResult execute(AIExecutionContext ctx, AIWorkflowDefinition.Node node);
}
