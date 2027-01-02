trigger AIRunTrigger on AI_Run__c(
  before insert,
  before update,
  before delete,
  after update
) {
  if (Trigger.isAfter) {
    AIRunNotification.afterUpdate(Trigger.new, Trigger.oldMap);
    return;
  }
  for (AI_Run__c row : Trigger.isDelete ? Trigger.old : Trigger.new) {
    if (!AIRunService.isWriting()) {
      if (
        row.Status__c != null ||
        Trigger.oldMap?.get(row.Id)?.Status__c != null ||
        row.Context_JSON__c != null ||
        row.Agent_Config_Snapshot__c != null
      )
        row.addError('Use the run service.');
    }
    if (!Trigger.isDelete)
      row.Active_Requirement__c = (row.Status__c == 'In Progress' ||
        row.Status__c == 'Waiting for Approval')
        ? String.valueOf(row.Requirement__c)
        : null;
  }
}
