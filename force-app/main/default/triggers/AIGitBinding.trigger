trigger AIGitBinding on AI_Approval__c(
  before insert,
  before update,
  before delete
) {
  if (!AIGitPublication.internalWrite()) {
    for (AI_Approval__c row : Trigger.isDelete ? Trigger.old : Trigger.new) {
      String prior = Trigger.oldMap?.get(row.Id)?.Git_State__c;
      if (
        prior != null &&
        !Trigger.isDelete &&
        !AIApprovalService.decidingApproval(row.Id)
      ) {
        row.addError('Use the approval review actions.');
        continue;
      }
      if (
        (prior != null &&
        (Trigger.isDelete || !prior.equals(row.Git_State__c))) ||
        (prior == null &&
        row.Git_State__c != null)
      )
        row.addError('Use the Git publication service.');
    }
  }
}
