// Run only the start node of a temporary requirement. Never enqueue an agent.
Assert.areEqual((Id)'00D4x000004zpcrEAA', UserInfo.getOrganizationId());
Savepoint beforeCheck = Database.setSavepoint();
try {
  AI_Workflow__c workflow = AIWorkflowService.latestActive('SOFTWARE_DEVELOPMENT');
  Assert.isNotNull(workflow, 'Requires the published sample workflow.');
  AIWorkflowDefinition graph = AIWorkflowParser.parse(workflow.Definition_JSON__c);
  Assert.areEqual('start', graph.getNode(graph.startNode).type);
  AI_Requirement__c sample = new AI_Requirement__c(
    Name = 'Temporary approval verification',
    Description__c = 'Synthetic test only',
    Workflow__c = workflow.Id
  );
  insert as user sample;
  AIApprovalService.Request req = new AIApprovalService.Request();
  req.runId = AIRunService.initialize(sample.Id);
  Assert.areEqual('In Progress', AIOrchestrationEngine.processOne(req.runId));
  req.stepRunId = [SELECT Id FROM AI_Step_Run__c WHERE Run__c = :req.runId WITH USER_MODE LIMIT 1].Id;
  req.approverId = UserInfo.getUserId();
  req.instructions = 'Check synthetic scope';
  req.contextJson = '{"summary":"Rollback only"}';
  req.attempt = 1;
  Id first = AIApprovalService.createApproval(req);
  Assert.areEqual(first, AIApprovalService.createApproval(req));
  Assert.isTrue(AIApprovalService.validateApprover(first));
  Assert.areEqual('Changes Requested', AIApprovalService.requestChanges(first, 'Clarify').Status__c);
  req.attempt++;
  Id second = AIApprovalService.createApproval(req);
  Assert.areEqual('Approved', AIApprovalService.approve(second, null).Status__c);
  AIApprovalService.cancelApproval(second);
  Assert.areEqual('Approved', AIApprovalService.getApproval(second).Status__c);
  Assert.areEqual('Clarify', AIApprovalService.getApproval(first).Comments__c);
  System.debug('Approval checks passed');
} finally {
  Database.rollback(beforeCheck);
}
