trigger AIRequirementTrigger on AI_Requirement__c(
  before insert,
  before update,
  before delete
) {
  for (AI_Requirement__c q : Trigger.isDelete ? Trigger.old : Trigger.new) {
    if (Trigger.isInsert) {
      if (
        q.Status__c != 'Draft' ||
        q.Submitted_By__c != null ||
        q.Submitted_Date__c != null
      )
        q.addError('Create a draft first.');
    } else if (
      !AIRunService.changingRequirement() && !AIWorkflowDispatcher.isWriting()
    ) {
      AI_Requirement__c oldRow = Trigger.oldMap.get(q.Id);
      if (
        oldRow.Status__c != 'Draft' ||
        q.Status__c != 'Draft' ||
        q.Submitted_By__c != oldRow.Submitted_By__c ||
        q.Submitted_Date__c != oldRow.Submitted_Date__c
      )
        q.addError(
          'Only draft requirements are editable. Use Requirements to submit.'
        );
    }
  }
}
