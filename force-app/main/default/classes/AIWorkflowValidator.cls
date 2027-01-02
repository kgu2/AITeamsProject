public with sharing class AIWorkflowValidator {
  public class Issue {
    @AuraEnabled
    public String nodeId { get; set; }
    @AuraEnabled
    public String message { get; set; }
    public Issue(String id, String text) {
      nodeId = id;
      message = text;
    }
  }
  public class Result {
    @AuraEnabled
    public Boolean isValid { get; set; }
    @AuraEnabled
    public List<Issue> errors { get; set; }
    @AuraEnabled
    public List<Issue> warnings { get; set; }
    public Result() {
      isValid = true;
      errors = new List<Issue>();
      warnings = new List<Issue>();
    }
    public void fail(String id, String text) {
      isValid = false;
      errors.add(new Issue(id, text));
    }
  }
  private static Set<String> walk(
    List<String> queue,
    Map<String, List<String>> edges
  ) {
    Set<String> seen = new Set<String>(queue);
    for (Integer i = 0; i < queue.size(); i++) {
      for (String target : edges.get(queue[i]))
        if (seen.add(target))
          queue.add(target);
    }
    return seen;
  }
  public static Result validate(AI_Workflow__c w) {
    Result r = new Result();
    if (
      w.Max_Steps__c == null ||
      w.Max_Steps__c < 1 ||
      w.Max_Steps__c > 999999 ||
      w.Max_Steps__c.scale() > 0
    )
      r.fail(null, 'Max steps must be an integer from 1 to 999999.');
    if (
      w.Max_Retries__c == null ||
      w.Max_Retries__c < 0 ||
      w.Max_Retries__c > 998 ||
      w.Max_Retries__c.scale() > 0
    )
      r.fail(null, 'Max retries must be an integer from 0 to 998.');
    AIWorkflowDefinition d;
    try {
      d = AIWorkflowParser.parse(w.Definition_JSON__c);
    } catch (AIWorkflowParser.ParseException e) {
      r.fail(e.nodeId, e.getMessage());
      return r;
    }
    Map<String, List<String>> edges = new Map<String, List<String>>();
    Map<String, List<String>> parents = new Map<String, List<String>>();
    Map<String, Integer> degree = new Map<String, Integer>();
    List<String> ends = new List<String>();
    Set<String> agents = new Set<String>();
    Map<String, Id> reviewers = new Map<String, Id>();
    Map<String, Integer> costs = new Map<String, Integer>();
    Integer starts = 0;
    for (AIWorkflowDefinition.Node n : d.nodes) {
      edges.put(n.id, new List<String>());
      parents.put(n.id, new List<String>());
      degree.put(n.id, 0);
      if (String.isBlank(n.label))
        r.warnings.add(new Issue(n.id, 'Consider adding a display label.'));
      Set<String> required = new Set<String>();
      if (n.type == 'start') {
        starts++;
        try {
          AIOrchestrationEngine.tokenLimit(n);
        } catch (AIExecutionContext.ExecutionException e) {
          r.fail(n.id, e.getMessage());
        }
        required.add('success');
      } else if (n.type == 'decision') {
        required.addAll(new List<String>{ 'match', 'otherwise' });
        try {
          AIDecisionNodeHandler.check(n, d);
        } catch (AIExecutionContext.ExecutionException e) {
          r.fail(n.id, e.getMessage());
        }
      } else if (AIGitAction.supports(n.type)) {
        if (
          n.type == 'runAutomatedTests' &&
          n.config.get('analyzeFailure') == true
        )
          required.add('failure');
        required.add('success');
      } else if (n.type == 'approval') {
        required.add('approved');
        try {
          Id reviewer = AIApprovalNodeHandler.configuredUser(n);
          if (reviewer != null)
            reviewers.put(n.id, reviewer);
        } catch (Exception e) {
          r.fail(
            n.id,
            'Approval needs a label, safe instructions and either runInitiator or specificUser with a User ID.'
          );
        }
      } else if (n.type == 'agent') {
        required.addAll(new List<String>{ 'success', 'failure' });
        if (String.isBlank(n.agentKey))
          r.fail(n.id, 'Agent key required.');
        else
          agents.add(n.agentKey);
      } else if (n.type == 'end') {
        ends.add(n.id);
        if (!new Set<String>{ 'Completed', 'Failed' }.contains(n.outcome))
          r.fail(n.id, 'End outcome must be Completed or Failed.');
      } else
        r.fail(n.id, 'This node type cannot be published yet.');
      if (n.type != 'end' && n.outcome != null)
        r.fail(n.id, 'Only end nodes may have outcomes.');
      if (n.type != 'agent' && n.agentKey != null)
        r.fail(n.id, 'Only agent nodes may specify agentKey.');
      if (n.transitions.keySet() != required)
        r.fail(
          n.id,
          n.type == 'end'
            ? 'End nodes cannot have transitions.'
            : 'Expected exactly these transitions: ' +
              String.join(new List<String>(required), ', ')
        );
    }
    if (!reviewers.isEmpty()) {
      Set<Id> ids = new Set<Id>(reviewers.values());
      Map<Id, User> users = new Map<Id, User>(
        [
          SELECT Id
          FROM User
          WHERE Id IN :ids AND IsActive = TRUE
          WITH USER_MODE
        ]
      );
      for (String nodeId : reviewers.keySet())
        if (!users.containsKey(reviewers.get(nodeId)))
          r.fail(nodeId, 'Approver must be an active, visible user.');
    }
    if (starts != 1)
      r.fail(null, 'Exactly one start node is required.');
    if (String.isBlank(d.startNode) || d.getNode(d.startNode)?.type != 'start')
      r.fail(null, 'startNode must identify the start node.');
    if (ends.isEmpty())
      r.fail(null, 'At least one end node is required.');
    Set<String> producers = new Set<String>();
    Set<String> testers = new Set<String>();
    Set<String> active = new Set<String>();
    if (!agents.isEmpty()) {
      for (AI_Agent__c a : [
        SELECT
          Agent_Key__c,
          Agent_Role__c,
          Is_Active__c,
          System_Prompt__c,
          Provider__c,
          Output_Format__c,
          Output_Schema__c,
          Tool_Configuration__c,
          Max_Output_Tokens__c
        FROM AI_Agent__c
        WHERE Agent_Key__c IN :agents AND Is_Active__c = TRUE
        WITH USER_MODE
      ]) {
        active.add(a.Agent_Key__c);
        try {
          if (
            a.Agent_Role__c == 'QA Engineer' &&
            a.Output_Format__c != 'GitHub Change Set' &&
            !AIToolRegistry.parse(a.Tool_Configuration__c).isEmpty()
          )
            testers.add(a.Agent_Key__c);
          AgentExecutionService.validateConfiguration(a);
          if (a.Output_Format__c == 'GitHub Change Set')
            producers.add(a.Agent_Key__c);
          if (a.Max_Output_Tokens__c != null && a.Max_Output_Tokens__c < 16)
            r.fail(null, 'Set at least 16 output tokens for ' + a.Agent_Key__c);
        } catch (LLMException e) {
          r.fail(null, a.Agent_Key__c + ': ' + e.getMessage());
        }
      }
    }
    for (AIWorkflowDefinition.Node n : d.nodes) {
      if (n.type == 'agent' && !active.contains(n.agentKey))
        r.fail(n.id, 'Agent missing, inactive or inaccessible.');
      for (String target : n.transitions.values()) {
        if (!edges.containsKey(target)) {
          r.fail(n.id, 'Invalid transition target: ' + target);
          continue;
        }
        edges.get(n.id).add(target);
        parents.get(target).add(n.id);
        degree.put(target, degree.get(target) + 1);
      }
    }
    Set<String> gitKinds = new Set<String>();
    for (AIWorkflowDefinition.Node node : d.nodes) {
      if (
        AIGitAction.supports(node.type) &&
        !gitKinds.add(
          AIQualityGate.enabled(node)
            ? 'qaGate'
            : AIPrecheck.enabled(node) ? 'precheck' : node.type
        )
      )
        r.fail(
          node.id,
          'Only one publication, one PR and one automated test step are supported per workflow.'
        );
      if (AIGitAction.supports(node.type)) {
        try {
          if (
            node.type == 'runAutomatedTests' &&
            node.config.get('analyzeFailure') == true &&
            producers.contains(
              d.getNode(node.transitions.get('failure'))?.agentKey
            )
          )
            r.fail(
              node.id,
              'Choose a text analysis agent for failed CI results.'
            );
          if (node.type == 'runAutomatedTests') {
            Integer extra = AIRemediation.validate(d, node, producers);
            AIDebugCycle.State debug = AIDebugCycle.configure(d, node);
            if (debug != null)
              extra += 2 * debug.cap;
            if (AIPrecheck.enabled(node)) {
              AIPrecheck.configure(d, node);
              extra += AIPrecheck.cost(d, node);
            }
            if (extra > 0)
              costs.put(node.id, extra);
          }
          for (String key : AIGitAction.sources(d, node)) {
            AIWorkflowDefinition.Node src = d.getNode(key);
            Map<String, List<String>> bypass = new Map<String, List<String>>(
              edges
            );
            if (
              node.type == 'runAutomatedTests' &&
              node.config.get('inspect') == true
            ) {
              if (AIQualityGate.enabled(node)) {
                if (!testers.contains(src.agentKey))
                  r.fail(
                    node.id,
                    'Choose a QA Engineer with repository tools.'
                  );
              } else if (!producers.contains(src.agentKey))
                r.fail(
                  node.id,
                  'Select a Developer producing a GitHub Change Set.'
                );
            } else if (src.type == 'agent' && producers.contains(src.agentKey))
              r.fail(
                node.id,
                'Remove ' +
                  key +
                  ' from additional context. The approved change set supplies the implementation summary.'
              );
            String fail = src.transitions.get('failure');
            bypass.put(
              key,
              edges.containsKey(fail)
                ? new List<String>{ fail }
                : new List<String>()
            );
            if (
              walk(new List<String>{ d.startNode }, bypass).contains(node.id) ||
              !walk(new List<String>{ d.startNode }, edges).contains(key)
            )
              r.fail(
                node.id,
                'All routes must include successful source ' + key
              );
          }
        } catch (Exception e) {
          r.fail(
            node.id,
            node.type == 'runAutomatedTests'
              ? AIQualityGate.enabled(node)
                  ? 'Connect validated Developer output directly to a QA Engineer and then a required QA execution gate.'
                  : AIPrecheck.enabled(node)
                      ? 'Place the check directly after the Developer, with a list of checks and 0 to 3 corrections.'
                      : node.config.containsKey('autoDebug') ||
                          node.config.containsKey('revisionLimit')
                          ? 'Automatic correction requires direct Developer success, required validation only, and one to three revisions.'
                          : AIRemediation.enabled(node)
                              ? 'Remediation requires a named failed step, 1-3 attempts, a reviewer as analyst, and a revisable Run Initiator approval targeting the change-set producer followed by publication, PR and tests.'
                              : 'Choose a publication and matching optional PR, mode and timeout. Failure analysis must route both agent outcomes to Failed.'
              : node.type == 'publishChanges'
                  ? 'Select an upstream human approval with a GitHub Change Set source.'
                  : 'Select an upstream Publish Approved Changes step, up to six distinct agent summaries, valid templates and a Boolean draft setting.'
          );
        }
      }
      if (node.type != 'approval')
        continue;
      try {
        if (node.config.get('changeSetSourceNodeId') instanceof String) {
          String sourceId = (String) node.config.get('changeSetSourceNodeId');
          AIWorkflowDefinition.Node producer = d.getNode(sourceId);
          if (
            producer?.type != 'agent' || !producers.contains(producer.agentKey)
          ) {
            r.fail(
              node.id,
              'Choose an upstream Developer node configured for GitHub Change Set.'
            );
          } else if (edges.containsKey(d.startNode)) {
            // Removing the success edge must make the approval unreachable.
            Map<String, List<String>> bypass = new Map<String, List<String>>(
              edges
            );
            String failure = producer.transitions.get('failure');
            bypass.put(
              sourceId,
              edges.containsKey(failure)
                ? new List<String>{ failure }
                : new List<String>()
            );
            if (walk(new List<String>{ d.startNode }, bypass).contains(node.id))
              r.fail(
                node.id,
                'Every route to this approval must pass through the change-set source successfully.'
              );
          }
        }
        Integer cap = AIApprovalNodeHandler.revisionLimit(node);
        if (cap == 0)
          continue;
        Integer replaySteps =
          AIApprovalNodeHandler.revisionPath(d, node).size() + 1;
        costs.put(node.id, replaySteps * cap);
      } catch (AIExecutionContext.ExecutionException e) {
        r.fail(node.id, e.getMessage());
      }
    }
    try {
      AIPublicationGate.configure(d);
    } catch (Exception e) {
      r.fail(
        null,
        'Publication must follow a final approval that every required validation, QA and code review step reaches successfully.'
      );
    }
    try {
      AIFeedback.State routes = AIFeedback.configure(d);
      if (routes != null) {
        Map<String, Integer> extra = AIFeedback.costs(d, routes);
        for (String key : extra.keySet())
          costs.put(key, (costs.get(key) ?? 0) + extra.get(key));
        for (AIWorkflowDefinition.Node n : d.nodes)
          if (
            n.type == 'agent' &&
            n.id != routes.producer &&
            producers.contains(n.agentKey) &&
            n.config.containsKey('feedbackTargets')
          )
            r.fail(n.id, 'Choose a text agent to review and route feedback.');
      }
    } catch (AIChangeSet.InvalidException e) {
      r.fail(
        null,
        'Feedback routing. ' +
        (AIFeedback.guidance.get(e.getMessage()) ?? 'Check configuration.')
      );
    }
    if (!costs.isEmpty()) {
      Integer agentCount = 0;
      for (AIWorkflowDefinition.Node n : d.nodes)
        if (n.type == 'agent')
          agentCount++;
      if (agentCount > 150)
        r.fail(
          null,
          'Revision workflows support at most 150 agents in the approval context.'
        );
    }
    Set<String> reached = edges.containsKey(d.startNode)
      ? walk(new List<String>{ d.startNode }, edges)
      : new Set<String>();
    Set<String> finished = walk(ends, parents);
    // Topological traversal checks disconnected cycles and the longest possible path.
    List<String> queue = new List<String>();
    Map<String, Integer> depth = new Map<String, Integer>();
    for (String id : edges.keySet()) {
      if (!reached.contains(id))
        r.fail(id, 'Unreachable node.');
      else if (!finished.contains(id))
        r.fail(id, 'No path to an end node.');
      if (degree.get(id) == 0)
        queue.add(id);
      depth.put(id, 1);
    }
    for (Integer i = 0; i < queue.size(); i++) {
      String id = queue[i];
      depth.put(id, depth.get(id) + (costs.get(id) ?? 0));
      if (depth.get(id) > w.Max_Steps__c)
        r.fail(id, 'Path exceeds max steps.');
      for (String target : edges.get(id)) {
        depth.put(target, Math.max(depth.get(target), depth.get(id) + 1));
        degree.put(target, degree.get(target) - 1);
        if (degree.get(target) == 0)
          queue.add(target);
      }
    }
    if (queue.size() != edges.size())
      r.fail(null, 'Cycles are not supported.');
    return r;
  }
}
