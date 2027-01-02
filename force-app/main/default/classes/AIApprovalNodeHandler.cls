public with sharing class AIApprovalNodeHandler implements AINodeHandler {
  public static Integer revisionLimit(AIWorkflowDefinition.Node gate) {
    Map<String, Object> cfg = gate.config;
    // AIFeedback owns the target and limit for structured feedback gates.
    if (cfg.containsKey('feedbackTargets') && !cfg.containsKey('allowRevision'))
      return 0;
    if (
      cfg.containsKey('allowRevision') &&
      !(cfg.get('allowRevision') instanceof Boolean)
    )
      throw new AIExecutionContext.ExecutionException(
        'allowRevision must be a Boolean.'
      );
    if ((Boolean) cfg.get('allowRevision') != true) {
      if (
        cfg.containsKey('revisionTargetNodeId') ||
        cfg.containsKey('maxRevisions')
      )
        throw new AIExecutionContext.ExecutionException(
          'Enable revisions before setting a target or limit.'
        );
      return 0;
    }
    Object cap = cfg.containsKey('maxRevisions') ? cfg.get('maxRevisions') : 3;
    if (!(cap instanceof Integer) || (Integer) cap < 1 || (Integer) cap > 10)
      throw new AIExecutionContext.ExecutionException(
        'maxRevisions must be an integer from 1 to 10.'
      );
    if (
      !(cfg.get('revisionTargetNodeId') instanceof String) ||
      String.isBlank((String) cfg.get('revisionTargetNodeId'))
    )
      throw new AIExecutionContext.ExecutionException(
        'Provide a revision target agent.'
      );
    return (Integer) cap;
  }
  public static AIWorkflowDefinition.Node revisionTarget(
    AIWorkflowDefinition d,
    AIWorkflowDefinition.Node gate
  ) {
    return revisionPath(d, gate)[0];
  }
  // Walk backwards from the gate. Every replayed success must be unavoidable,
  // and no decision or other human approval may be crossed.
  public static List<AIWorkflowDefinition.Node> revisionPath(
    AIWorkflowDefinition d,
    AIWorkflowDefinition.Node gate
  ) {
    if (gate?.type != 'approval' || revisionLimit(gate) == 0)
      throw new AIExecutionContext.ExecutionException('Invalid revision gate.');
    String target = (String) gate.config.get('revisionTargetNodeId');
    Map<String, AIWorkflowDefinition.Node> byId = new Map<String, AIWorkflowDefinition.Node>();
    Map<String, AIWorkflowDefinition.Node> parent = new Map<String, AIWorkflowDefinition.Node>();
    for (AIWorkflowDefinition.Node n : d.nodes) {
      byId.put(n.id, n);
      for (String next : n.transitions.values())
        parent.put(next, parent.containsKey(next) ? null : n);
    }
    List<AIWorkflowDefinition.Node> path = new List<AIWorkflowDefinition.Node>();
    Set<String> seen = new Set<String>{ gate.id };
    String cursor = gate.id;
    while (true) {
      AIWorkflowDefinition.Node agent = parent.get(cursor);
      Boolean checks = AIPrecheck.enabled(agent);
      if (
        (agent?.type != 'agent' && !checks) ||
        !seen.add(agent.id) ||
        !cursor.equals(agent.transitions.get('success'))
      )
        throw new AIExecutionContext.ExecutionException(
          'Choose a revision target connected by a single chain of successful agents to this approval.'
        );
      AIWorkflowDefinition.Node failed = byId.get(
        agent.transitions.get('failure')
      );
      if (!checks && (failed?.type != 'end' || failed.outcome != 'Failed'))
        throw new AIExecutionContext.ExecutionException(
          'Each agent in a revision must route failure to a Failed end.'
        );
      if (path.isEmpty())
        path.add(agent);
      else
        path.add(0, agent);
      if (!checks && target.equals(agent.id))
        break;
      cursor = agent.id;
    }
    return path;
  }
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
    if (
      config.containsKey('changeSetSourceNodeId') &&
      (!(config.get('changeSetSourceNodeId') instanceof String) ||
      String.isBlank((String) config.get('changeSetSourceNodeId')))
    )
      throw new AIExecutionContext.ExecutionException(
        'Choose a valid change-set source.'
      );
    Set<String> keys = new Set<String>(config.keySet());
    keys.remove('changeSetSourceNodeId');
    keys.removeAll(
      new Set<String>{
        'allowRevision',
        'revisionTargetNodeId',
        'maxRevisions',
        'feedbackTargets'
      }
    );
    if ('runInitiator'.equals(strategy) && keys.size() == 2)
      return null;
    if ('specificUser'.equals(strategy) && keys.size() == 3) {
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
    List<Id> sourceSteps = new List<Id>();
    Boolean completeManifest = true;
    Integer cap = revisionLimit(node);
    Map<String, Object> context = new Map<String, Object>();
    Id targetVersion;
    if (c.feedback != null) {
      AIFeedback.assertCurrent(c);
      context.put('escalation', AIFeedback.escalation(c, node.id));
      AIFeedback.Cycle cycle = c.feedback.latest();
      if (cycle != null)
        versions.add(cycle.feedbackVersion);
    }
    Map<String, String> choices = AIFeedback.targets(node);
    if (!choices.isEmpty()) {
      List<Object> targets = new List<Object>();
      for (String kind : choices.keySet()) {
        AIExecutionContext.NodeOutput current = c.outputs.get(
          choices.get(kind)
        );
        if (current?.stepId == null || current.outcome != 'success')
          throw new AIExecutionContext.ExecutionException(
            'Missing completed revision target.'
          );
        AIWorkflowDefinition.Node target = c.workflow.getNode(
          choices.get(kind)
        );
        targets.add(
          new Map<String, Object>{
            'category' => kind,
            'node' => target.id,
            'agent' => target.agentKey,
            'stepId' => current.stepId
          }
        );
        if (kind == AIFeedback.defaultCategory(node)) {
          context.put('targetStepId', current.stepId);
          context.put('targetAgent', target.agentKey);
          targetVersion = current.versionId;
        }
      }
      context.put('targets', targets);
      context.put('revisionNumber', AIFeedback.used(c.feedback, node.id));
      context.put('maxRevisions', AIFeedback.gateLimit(node));
    }
    if (cap > 0) {
      AIWorkflowDefinition.Node target = revisionTarget(c.workflow, node);
      AIExecutionContext.NodeOutput current = c.outputs.get(target.id);
      if (current?.stepId == null || current.outcome != 'success')
        throw new AIExecutionContext.ExecutionException(
          'Missing completed revision target.'
        );
      context.put('targetStepId', current.stepId);
      context.put('targetAgent', target.agentKey);
      context.put('revisionNumber', current.revisionNumber ?? 0);
      context.put('maxRevisions', cap);
      targetVersion = current.versionId;
    }
    String sourceKey = (String) node.config.get('changeSetSourceNodeId');
    AIExecutionContext.NodeOutput proposal;
    if (sourceKey != null) {
      AIWorkflowDefinition.Node producer = c.workflow.getNode(sourceKey);
      proposal = c.outputs.get(sourceKey);
      if (
        producer?.type != 'agent' ||
        c.agents.get(producer.agentKey)?.Output_Format__c !=
        'GitHub Change Set' ||
        proposal?.outcome != 'success' ||
        proposal.stepId == null ||
        proposal.versionId == null ||
        String.isBlank(proposal.proposalHash)
      )
        throw new AIExecutionContext.ExecutionException(
          'The configured Developer proposal is missing or invalid.'
        );
      targetVersion = proposal.versionId;
      if (c.qa != null)
        versions.add(c.qa.reportId);
      if (c.debugging != null) {
        versions.add(c.debugging.verifiedVersion);
        versions.add(c.debugging.latest().reportId);
      }
    } else if (cap > 0) {
      // Compatibility for prompt-marker workflows from Step 5.6 only.
      AIWorkflowDefinition.Node prior = revisionTarget(c.workflow, node);
      AIExecutionContext.NodeOutput candidate = c.outputs.get(prior.id);
      if (
        candidate?.proposalHash != null &&
        c.agents.get(prior.agentKey)?.Output_Format__c != 'GitHub Change Set'
      )
        proposal = candidate;
    }
    for (AIWorkflowDefinition.Node source : c.workflow.nodes) {
      if (proposal != null && source.type == 'runAutomatedTests')
        versions.add(c.outputs.get(source.id)?.versionId);
      if (source.type != 'agent' || !c.outputs.containsKey(source.id))
        continue;
      sources.add(source.id);
      AIExecutionContext.NodeOutput value = c.outputs.get(source.id);
      if (value?.outcome == 'success') {
        if (value.stepId == null)
          completeManifest = false;
        else
          sourceSteps.add(value.stepId);
      }
      Id version = c.outputs.get(source.id)?.versionId;
      if (version != null)
        versions.add(version);
    }
    if (proposal != null && c.metadata.get('traceInputs') == 'true') {
      Map<Id, AI_Step_Run__c> manifest = new Map<Id, AI_Step_Run__c>(
        [
          SELECT Id, Node_Key__c, Sequence__c
          FROM AI_Step_Run__c
          WHERE
            Run__c = :c.runId
            AND Id IN :sourceSteps
            AND Status__c = 'Completed'
          WITH USER_MODE
        ]
      );
      AI_Step_Run__c origin = manifest.get(proposal.stepId);
      if (
        origin == null ||
        !completeManifest ||
        manifest.size() != sourceSteps.size()
      )
        throw new AIExecutionContext.ExecutionException(
          'Incomplete review history.'
        );
      for (AI_Step_Run__c item : manifest.values()) {
        if (
          item.Sequence__c > origin.Sequence__c &&
          c.outputs.get(item.Node_Key__c)?.reviewed?.get(sourceKey) !=
          proposal.versionId
        )
          throw new AIExecutionContext.ExecutionException(
            'An assessment used a superseded proposal. Request a new review.'
          );
      }
    }
    if (c.fix != null && node.id == c.fix.gate) {
      for (AIRemediation.Cycle h : c.fix.history) {
        versions.add(h.failedVersion);
        versions.add(h.analysisVersion);
      }
    }
    req.artifactIds = new List<Id>();
    versions.remove(null);
    if (!versions.isEmpty()) {
      for (ContentVersion v : [
        SELECT Id, ContentDocumentId
        FROM ContentVersion
        WHERE Id IN :versions
        WITH USER_MODE
        ORDER BY CreatedDate DESC, Id DESC
      ]) {
        if (v.Id == targetVersion && !req.artifactIds.isEmpty())
          req.artifactIds.add(0, v.ContentDocumentId);
        else if (req.artifactIds.size() < 20)
          req.artifactIds.add(v.ContentDocumentId);
      }
      if (req.artifactIds.size() > 20)
        req.artifactIds.remove(20);
    }
    if (completeManifest && sourceSteps.size() <= 150)
      context.put('sourceStepIds', sourceSteps);
    context.put(
      'summary',
      node.label +
        ' | ' +
        node.id +
        ' | Upstream agents: ' +
        String.join(sources, ', ').left(2500)
    );
    req.contextJson = JSON.serialize(context);
    Id approvalId = AIApprovalService.createApproval(req);
    if (proposal != null)
      AIGitPublication.bind(approvalId, c, proposal);
    return approvalId;
  }
}
