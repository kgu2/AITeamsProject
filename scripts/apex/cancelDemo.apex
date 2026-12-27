Assert.areEqual((Id)'00D4x000004zpcrEAA',UserInfo.getOrganizationId());
Id actor = UserInfo.getUserId();
List<AI_Approval__c> pending = [
  SELECT Id, Run__c FROM AI_Approval__c
  WHERE Run__r.Workflow__r.Developer_Key__c = 'APPROVAL_DEMO43_V1'
    AND Run__r.CreatedById = :actor AND Assigned_To__c = :actor
    AND Run__r.Status__c = 'Waiting for Approval'
    AND Step_Run__r.Node_Key__c = 'review' AND Status__c = 'Pending'
  WITH USER_MODE LIMIT 2
];
Assert.areEqual(1,pending.size(),'Expected exactly one waiting approval for your demo run.');
AI_Approval__c item = pending[0];
AICancellationService.cancel(item.Run__c);
Assert.areEqual('Cancelled',AIApprovalService.getApproval(item.Id).Status__c);
Assert.areEqual('Cancelled',AIRunService.state(item.Run__c).Status__c);
