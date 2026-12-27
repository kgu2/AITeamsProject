// Runs an agent and can incur provider charges.
Assert.areEqual((Id)'00D4x000004zpcrEAA',UserInfo.getOrganizationId());
AI_Workflow__c demo = AIWorkflowService.latestActive('APPROVAL_DEMO43');
Assert.areEqual('APPROVAL_DEMO43_V1',demo?.Developer_Key__c);
Id actor = UserInfo.getUserId();
Assert.areEqual(0,[SELECT COUNT() FROM AI_Run__c WHERE Workflow__c=:demo.Id AND CreatedById=:actor AND Status__c IN ('In Progress','Waiting for Approval') WITH USER_MODE]);
AI_Requirement__c sample = new AI_Requirement__c(
  Name='Approval demo '+System.now().getTime(), Workflow__c=demo.Id, Priority__c='Medium',
  Description__c='Design a library book renewal flow. Allow one renewal unless another member has reserved the book.',
  Acceptance_Criteria__c='Block a second renewal and respect holds.',
  Additional_Context__c='Synthetic test. Keep responses under 250 words.'
);
insert as user sample;
Id runId = AIRunService.initialize(sample.Id,24000);
AIWorkflowDispatcher.start(runId);
System.debug('Approval demo run ' + runId);
