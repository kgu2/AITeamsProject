public with sharing class AIWorkflowExecutionQueueable implements Queueable, Database.AllowsCallouts {
  private Id runId;
  @TestVisible
  public static Id runningJob { get; private set; }
  private String executionKey, token;
  public AIWorkflowExecutionQueueable(
    Id runId,
    String executionKey,
    String token
  ) {
    this.runId = runId;
    this.executionKey = executionKey;
    this.token = token;
  }
  public void execute(QueueableContext ctx) {
    System.attachFinalizer(
      new AIExecutionFinalizer(runId, executionKey, token)
    );
    runningJob = ctx.getJobId();
    try {
      AIRunService.executeClaim(runId, executionKey, token, runningJob);
    } finally {
      runningJob = null;
    }
  }
}
