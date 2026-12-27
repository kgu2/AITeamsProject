public with sharing class AIExecutionFinalizer implements Finalizer {
  private Id runId;
  private String executionKey, token;
  public AIExecutionFinalizer(Id runId, String executionKey, String token) {
    this.runId = runId;
    this.executionKey = executionKey;
    this.token = token;
  }
  public void execute(FinalizerContext ctx) {
    complete(ctx.getResult(), ctx.getAsyncApexJobId());
  }
  @TestVisible
  private void complete(ParentJobResult result, Id job) {
    if (result != ParentJobResult.SUCCESS)
      AIWorkflowDispatcher.reconcile(runId, executionKey, token, job, false);
  }
}
