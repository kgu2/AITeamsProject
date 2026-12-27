public with sharing class AIApprovalNodeHandler implements AINodeHandler {
  // Null denotes the persisted run creator, never the current worker.
  public static Id configuredUser(AIWorkflowDefinition.Node node) {
    Map<String, Object> config = node.config;
    String instructions = (String) config.get('instructions');
    String strategy = (String) config.get('assignment');
    if (
      String.isBlank(node.label) ||
      node.label.length() > 255 ||
      String.isBlank(instructions) ||
      instructions.length() > 8192 ||
      AIApprovalService.sensitive(instructions) ||
      AIApprovalService.sensitive(node.label)
    )
      throw new AIExecutionContext.ExecutionException(
        'Invalid approval instructions.'
      );
    if ('runInitiator'.equals(strategy) && config.size() == 2)
      return null;
    if ('specificUser'.equals(strategy) && config.size() == 3) {
      Id reviewer = (Id) (String) config.get('userId');
      if (reviewer != null && reviewer.getSObjectType() == User.SObjectType)
        return reviewer;
    }
    throw new AIExecutionContext.ExecutionException(
      'Invalid approver assignment.'
    );
  }
  public AINodeResult execute(
    AIExecutionContext c,
    AIWorkflowDefinition.Node node
  ) {
    configuredUser(node);
    AITransitionService.resolve(c, node, new AINodeResult('approved'));
    AINodeResult result = new AINodeResult('pending');
    result.waiting = true;
    return result;
  }
  public static Id open(
    AIExecutionContext c,
    AIWorkflowDefinition.Node node,
    AI_Step_Run__c step
  ) {
    AIApprovalService.Request req = new AIApprovalService.Request();
    req.runId = c.runId;
    req.stepRunId = step.Id;
    req.attempt = step.Attempt_Number__c.intValue();
    req.approverId = configuredUser(node);
    if (req.approverId == null)
      req.approverId = [
        SELECT CreatedById
        FROM AI_Run__c
        WHERE Id = :c.runId
        WITH USER_MODE
      ]
      .CreatedById;
    req.instructions = (String) node.config.get('instructions');
    Set<Id> versions = new Set<Id>();
    List<String> sources = new List<String>();
    for (AIWorkflowDefinition.Node source : c.workflow.nodes) {
      if (source.type != 'agent' || !c.outputs.containsKey(source.id))
        continue;
      sources.add(source.id);
      Id version = c.outputs.get(source.id)?.versionId;
      if (version != null)
        versions.add(version);
    }
    req.artifactIds = new List<Id>();
    if (!versions.isEmpty()) {
      for (ContentVersion v : [
        SELECT ContentDocumentId
        FROM ContentVersion
        WHERE Id IN :versions
        WITH USER_MODE
        ORDER BY CreatedDate DESC, Id DESC
        LIMIT 20
      ])
        req.artifactIds.add(v.ContentDocumentId);
    }
    req.contextJson = JSON.serialize(
      new Map<String, String>{
        'summary' => node.label +
        ' | ' +
        node.id +
        ' | Upstream agents: ' +
        String.join(sources, ', ').left(3000)
      }
    );
    return AIApprovalService.createApproval(req);
  }
}
