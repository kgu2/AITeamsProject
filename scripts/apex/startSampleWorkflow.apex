// Running this script creates a requirement and can incur provider charges.
AI_Workflow__c workflow = AIWorkflowService.latestActive(
  'SOFTWARE_DEVELOPMENT'
);
Assert.isNotNull(workflow, 'Publish the BA-to-Architect workflow first.');
AIWorkflowDefinition definition = AIWorkflowParser.parse(
  workflow.Definition_JSON__c
);
Set<String> keys = new Set<String>();
for (AIWorkflowDefinition.Node node : definition.nodes)
  if (node.type == 'agent')
    keys.add(node.agentKey);
Assert.areEqual(
  new Set<String>{ 'business_analyst', 'solution_architect' },
  keys
);
AI_Requirement__c requirement = new AI_Requirement__c(
  Name = 'Synthetic library renewal ' + System.now().getTime(),
  Workflow__c = workflow.Id,
  Status__c = 'Submitted',
  Priority__c = 'Medium',
  Submitted_By__c = UserInfo.getUserId(),
  Submitted_Date__c = System.now(),
  Description__c = 'A library member can renew a borrowed book once when nobody has reserved it.',
  Acceptance_Criteria__c = 'Allow one renewal. Reject a second renewal or an existing reservation.',
  Additional_Context__c = 'Synthetic design exercise only. Keep each response under 250 words.'
);
insert as user requirement;
Id runId = AIRunService.initialize(requirement.Id, 24000);
AIWorkflowDispatcher.start(runId);
System.debug('AgentOps run ' + runId);
