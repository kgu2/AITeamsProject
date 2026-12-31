public with sharing class AIOrchestrationEngine {
  public static Integer tokenLimit(AIWorkflowDefinition.Node n) {
    if (!n.config.containsKey('maxTokens'))
      return 100000;
    Object budget = n.config.get('maxTokens');
    if (
      !(budget instanceof Integer) ||
      (Integer) budget < 1 ||
      (Integer) budget > 100000000
    )
      throw new AIExecutionContext.ExecutionException(
        'Invalid maxTokens (1–100000000).'
      );
    return (Integer) budget;
  }
  public static String processOne(Id runId) {
    return AIRunService.advance(runId);
  }
  public static AINodeResult evaluate(AIExecutionContext c) {
    AINodeResult r;
    try {
      AIWorkflowDefinition.Node n = AITransitionService.current(c);
      if (n.type == 'agent' && c.conversation == null) {
        try {
          AIFeedback.charge(c, false);
        } catch (AIChangeSet.InvalidException spent) {
          r = AINodeResult.failure(spent.getMessage(), true);
          r.metadata.put('errorCode', spent.getMessage());
          return r;
        }
      }
      r = AINodeHandlerRegistry.resolve(n.type).execute(c, n);
      if (
        !r.fatal &&
        !r.waiting &&
        !r.checkpoint &&
        !(AIGitAction.supports(n.type) && r.status == 'Failed')
      )
        r.nextNode = AITransitionService.resolve(c, n, r);
      return r;
    } catch (Exception e) {
      if (r == null)
        r = new AINodeResult('failure');
      r.status = 'Failed';
      r.fatal = true;
      r.error = e instanceof AIExecutionContext.ExecutionException
        ? e.getMessage()
        : 'Node execution failed.';
      return r;
    }
  }
}
