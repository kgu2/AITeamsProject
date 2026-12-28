public with sharing class AIExecutionFinalizer implements Finalizer {
  private Id runId;
  private String executionKey, token;
  public AIExecutionFinalizer(Id runId, String executionKey, String token) {
    this.runId = runId;
    this.executionKey = executionKey;
    this.token = token;
  }
  public void execute(FinalizerContext ctx) {
    complete(ctx.getResult(), ctx.getAsyncApexJobId(), ctx.getException());
  }
  @TestVisible
  private void complete(ParentJobResult result, Id job, Exception cause) {
    // Keep exception text private. The provider outcome may still be unknown.
    if (result != ParentJobResult.SUCCESS)
      AIWorkflowDispatcher.reconcile(
        runId,
        executionKey,
        token,
        job,
        false,
        cause?.getMessage()?.contains('Regex too complicated') == true
      );
  }
}
