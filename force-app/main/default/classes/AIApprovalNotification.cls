public with sharing class AIApprovalNotification implements Queueable {
  private Id approvalId;
  @TestVisible
  private AIApprovalNotification(Id value) {
    approvalId = value;
  }
  @TestVisible
  private static List<Id> scheduled = new List<Id>();
  @TestVisible
  private static Boolean simulateFailure = false;
  @TestVisible
  private static Integer failures = 0;
  @TestVisible
  private static Id recipient;
  @TestVisible
  private static String body;
  @TestVisible
  private static String destination;
  private class DispatchException extends Exception {
  }
  private static void diagnostic(Id value, String reason) {
    failures++;
    System.debug(
      LoggingLevel.ERROR,
      'AgentOps approval notification skipped ' + value + ' ' + reason
    );
  }
  // The approval gate pauses execution, so no workflow continuation is chained here.
  public static void afterInsert(Id value) {
    try {
      if (!AIWorkflowDispatcher.canChain()) {
        diagnostic(value, 'Queueable capacity');
        return;
      }
      if (Test.isRunningTest()) {
        if (simulateFailure)
          throw new DispatchException();
        scheduled.add(value);
        return;
      }
      System.enqueueJob(new AIApprovalNotification(value));
    } catch (Exception e) {
      diagnostic(value, e.getTypeName());
    }
  }
  public void execute(QueueableContext context) {
    try {
      List<AI_Approval__c> rows = [
        SELECT
          Name,
          Assigned_To__c,
          Run__c,
          Run__r.Name,
          Run__r.Requirement__r.Name,
          Run__r.Requirement__r.Project__r.Build_Workflow_Key__c,
          Run__r.Workflow__r.Workflow_Key__c,
          Step_Run__c,
          Context_JSON__c
        FROM AI_Approval__c
        WHERE Id = :approvalId AND Status__c = 'Pending'
        WITH USER_MODE
      ];
      if (rows.isEmpty())
        return;
      AI_Approval__c row = rows[0];
      Map<String, Object> info = String.isBlank(row.Context_JSON__c)
        ? new Map<String, Object>()
        : (Map<String, Object>) JSON.deserializeUntyped(row.Context_JSON__c);
      Integer revision = (Integer) info.get('revisionNumber');
      recipient = row.Assigned_To__c;
      // The name of the request stays with the person who wrote it.
      body =
        (recipient == UserInfo.getUserId()
          ? row.Run__r.Requirement__r.Name
          : row.Name) +
        ' · ' +
        row.Run__r.Name +
        (revision != null && revision > 0 ? ' · Revision ' + revision : '');
      destination = AIRunNotification.destination(row.Run__r, row.Step_Run__c);
      if (simulateFailure)
        throw new DispatchException();
      AIRunNotification.send(
        'Your approval is needed',
        body,
        destination,
        recipient
      );
    } catch (Exception e) {
      diagnostic(approvalId, e.getTypeName());
    }
  }
}
