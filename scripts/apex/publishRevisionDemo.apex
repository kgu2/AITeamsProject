Assert.areEqual((Id)'00D4x000004zpcrEAA',UserInfo.getOrganizationId());
String family = 'REVISION_DEMO45';
Assert.areEqual(0,[SELECT COUNT() FROM AI_Workflow__c WHERE Workflow_Key__c=:family WITH USER_MODE], 'Demo family already exists. Review it before reuse.');
AI_Workflow__c demo = new AI_Workflow__c(
  Name='Design Revision Demo 4.5', Workflow_Key__c=family, Developer_Key__c=family+'_V1',
  Version__c=1, Status__c='Draft', Is_Active__c=false, Max_Steps__c=12, Max_Retries__c=0,
  Definition_JSON__c='{"schemaVersion":1,"startNode":"start","nodes":[{"id":"start","type":"start","label":"Start","transitions":{"success":"ba"}},{"id":"ba","type":"agent","label":"Business Analyst","agentKey":"business_analyst","config":{},"transitions":{"success":"architect","failure":"failed"}},{"id":"architect","type":"agent","label":"Solution Architect","agentKey":"solution_architect","config":{},"transitions":{"success":"design_review","failure":"failed"}},{"id":"design_review","type":"approval","label":"Design Approval","config":{"assignment":"runInitiator","instructions":"Check the solution design for security, acceptance criteria and implementation risks. Request changes if needed.","allowRevision":true,"revisionTargetNodeId":"architect","maxRevisions":2},"transitions":{"approved":"develop"}},{"id":"develop","type":"agent","label":"Developer","agentKey":"developer","transitions":{"success":"completed","failure":"failed"}},{"id":"completed","type":"end","label":"Completed","outcome":"Completed"},{"id":"failed","type":"end","label":"Failed","outcome":"Failed"}]}'
);
insert as user demo;
AIWorkflowValidator.Result validation = AIWorkflowService.validateDraft(demo.Id);
Assert.isTrue(validation.isValid, JSON.serialize(validation.errors));
AIWorkflowValidator.Result publication = AIWorkflowService.publish(demo.Id);
Assert.isTrue(publication.isValid, JSON.serialize(publication.errors));
System.debug('Published demo ' + demo.Id);
