public with sharing class AIRecoveryService {
  public static Boolean isLive(Id jobId) {
    if (jobId == null)
      return false;
    List<AsyncApexJob> jobs = [
      SELECT Id, Status
      FROM AsyncApexJob
      WHERE Id = :jobId
      WITH USER_MODE
    ];
    return !jobs.isEmpty() &&
      !new Set<String>{ 'Completed', 'Failed', 'Aborted' }
        .contains(jobs[0].Status);
  }
  public static void recover(Id runId) {
    AIWorkflowDispatcher.reconcile(runId, null, null, null, false);
  }
  public static void sweep() {
    Datetime now = System.now(), stale = now.addMinutes(-5);
    for (AI_Run__c row : [
      SELECT Id
      FROM AI_Run__c
      WHERE
        Status__c = 'In Progress'
        AND (Next_Execution_At__c <= :now
        OR Execution_Deadline__c <= :now
        OR Execution_Deadline__c = NULL
        OR Cancellation_Requested__c = TRUE
        OR (Active_Execution_Key__c != NULL
        AND Last_Activity__c <= :stale))
      WITH USER_MODE
      ORDER BY Last_Activity__c ASC
      LIMIT 10
    ]) {
      try {
        recover(row.Id);
      } catch (Exception ignored) {
        System.debug(
          LoggingLevel.WARN,
          'Reconciliation failed for run ' + row.Id
        );
      }
    }
  }
}
