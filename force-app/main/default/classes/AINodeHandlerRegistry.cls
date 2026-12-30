public class AINodeHandlerRegistry {
  public static AINodeHandler resolve(String kind) {
    switch on kind {
      when 'runAutomatedTests', 'publishChanges', 'createPullRequest' {
        return new AIGitAction();
      }
      when 'start' {
        return new AIStartNodeHandler();
      }
      when 'approval' {
        return new AIApprovalNodeHandler();
      }
      when 'agent' {
        return new AIAgentNodeHandler();
      }
      when 'decision' {
        return new AIDecisionNodeHandler();
      }
      when 'end' {
        return new AIEndNodeHandler();
      }
      when else {
        throw new AIExecutionContext.ExecutionException(
          'Unsupported node type.'
        );
      }
    }
  }
}
