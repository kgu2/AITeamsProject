// Tells the person who started a run that it finished or stopped. A problem with
// a notification never affects the run.
public with sharing class AIRunNotification implements Queueable {
  private static final String TYPE = 'AgentOps_Approval_Required';
  private Id runId;
  @TestVisible
  private AIRunNotification(Id value) {
    runId = value;
  }
  @TestVisible
  private static List<Id> scheduled = new List<Id>();
  @TestVisible
  private static String title,
    body,
    target;
  public static void afterUpdate(
    List<AI_Run__c> rows,
    Map<Id, AI_Run__c> before
  ) {
    for (AI_Run__c row : rows) {
      if (
        row.Status__c == before.get(row.Id).Status__c ||
        (row.Status__c != 'Completed' &&
        row.Status__c != 'Failed')
      )
        continue;
      try {
        // A trigger may not ask for the depth of the job chain, so canChain
        // cannot be used here.
        if (Limits.getQueueableJobs() >= Limits.getLimitQueueableJobs())
          continue;
        if (Test.isRunningTest())
          scheduled.add(row.Id);
        else
          System.enqueueJob(new AIRunNotification(row.Id));
      } catch (Exception e) {
        System.debug(
          LoggingLevel.ERROR,
          'AgentOps notification skipped ' + row.Id + ' ' + e.getTypeName()
        );
      }
    }
  }
  public void execute(QueueableContext context) {
    try {
      List<AI_Run__c> rows = [
        SELECT
          Name,
          Status__c,
          CreatedById,
          Requirement__r.Name,
          Requirement__r.Project__r.Build_Workflow_Key__c,
          Workflow__r.Workflow_Key__c
        FROM AI_Run__c
        WHERE Id = :runId AND Status__c IN ('Completed', 'Failed')
        WITH USER_MODE
      ];
      // Someone may have continued the run in the meantime.
      if (rows.isEmpty())
        return;
      AI_Run__c row = rows[0];
      title = row.Status__c == 'Completed'
        ? 'Your build is finished'
        : 'Your build stopped';
      body = row.Requirement__r.Name + ' · ' + row.Name;
      target = destination(row, null);
      send(title, body, target, row.CreatedById);
    } catch (Exception e) {
      System.debug(
        LoggingLevel.ERROR,
        'AgentOps notification failed ' + runId + ' ' + e.getTypeName()
      );
    }
  }
  // Runs that were started in the Build tab open there. Others open in Run Monitoring.
  public static String destination(AI_Run__c row, Id step) {
    String key = row.Requirement__r.Project__r?.Build_Workflow_Key__c;
    Boolean build =
      key != null && key.equalsIgnoreCase(row.Workflow__r.Workflow_Key__c);
    Map<String, String> state = new Map<String, String>{
      'c__runId' => String.valueOf(row.Id)
    };
    if (!build && step != null)
      state.put('c__stepId', String.valueOf(step));
    return JSON.serialize(
      new Map<String, Object>{
        'type' => 'standard__navItemPage',
        'attributes' => new Map<String, String>{
          'apiName' => build ? 'AgentOps_Build' : 'Run_Monitoring'
        },
        'state' => state
      }
    );
  }
  public static void send(
    String title,
    String body,
    String destination,
    Id recipient
  ) {
    Messaging.CustomNotification note = new Messaging.CustomNotification();
    note.setTitle(title);
    note.setBody(body);
    note.setTargetPageRef(destination);
    if (Test.isRunningTest())
      return;
    note.setNotificationTypeId(
      [
        SELECT Id
        FROM CustomNotificationType
        WHERE DeveloperName = :TYPE AND NamespacePrefix = NULL
        LIMIT 1
      ]
      .Id
    );
    note.send(new Set<String>{ String.valueOf(recipient) });
  }
}
