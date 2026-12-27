public with sharing class AICancellationService {
  public static void cancel(Id runId) {
    AIWorkflowDispatcher.reconcile(runId, null, null, null, true);
  }
  public static void abortQueued(Id jobId) {
    try {
      List<AsyncApexJob> jobs = [
        SELECT Id, Status
        FROM AsyncApexJob
        WHERE
          Id = :jobId
          AND ApexClass.Name IN (
            'AIWorkflowExecutionQueueable',
            'AIWorkflowDispatchQueueable'
          )
        WITH USER_MODE
      ];
      if (
        !jobs.isEmpty() &&
        new Set<String>{ 'Queued', 'Holding', 'Preparing' }
          .contains(jobs[0].Status)
      )
        System.abortJob(jobId);
    } catch (Exception ignored) {
      /* Ownership is already revoked, including when abort races startup. */
    }
  }
}
