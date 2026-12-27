public with sharing class AIWorkflowDispatchQueueable implements Queueable {
  private Id runId;
  public AIWorkflowDispatchQueueable(Id runId) {
    this.runId = runId;
  }
  public void execute(QueueableContext ctx) {
    AIWorkflowDispatcher.claim(runId, ctx.getJobId());
  }
}
