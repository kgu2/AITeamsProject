Assert.areEqual((Id)'00D4x000004zpcrEAA', UserInfo.getOrganizationId());
List<AI_Approval__c> inbox = AIApprovalService.getPendingApprovals();
for (AI_Approval__c item : inbox) {
  Assert.areEqual(UserInfo.getUserId(), item.Assigned_To__c);
  Assert.areEqual('Pending', item.Status__c);
}
System.debug('Pending approvals in first page = ' + inbox.size());
