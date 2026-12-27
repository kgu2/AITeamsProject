trigger AIWorkflowTrigger on AI_Workflow__c(
  before insert,
  before update,
  before delete
) {
  if (Trigger.isDelete) {
    for (AI_Workflow__c w : Trigger.old)
      if (w.Status__c != 'Draft')
        w.addError('Archive workflows instead of deleting history.');
  } else
    AIWorkflowService.guard(Trigger.new, Trigger.oldMap);
}
