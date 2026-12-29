trigger AIStepRunTrigger on AI_Step_Run__c(
  before insert,
  before update,
  before delete
) {
  if (!AIRunService.isWriting() && !AIGitPull.refreshing()) {
    for (AI_Step_Run__c step : Trigger.isDelete ? Trigger.old : Trigger.new)
      if (
        step.Status__c != null ||
        Trigger.oldMap?.get(step.Id)?.Status__c != null ||
        step.Execution_Key__c != null ||
        Trigger.oldMap?.get(step.Id)?.Execution_Key__c != null
      )
        step.addError('Execution history is managed by the run service.');
  }
}
