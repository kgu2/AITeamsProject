public with sharing class AIGitAction implements AINodeHandler {
  public static Boolean supports(String kind) {
    return kind == 'runAutomatedTests' ||
      kind == 'publishChanges' ||
      kind == 'createPullRequest';
  }
  public static List<String> sources(
    AIWorkflowDefinition d,
    AIWorkflowDefinition.Node n
  ) {
    if (n.type == 'runAutomatedTests')
      return AICiConfig.sources(d, n);
    Map<String, Object> cfg = n.config;
    Boolean pr = n.type == 'createPullRequest';
    String key = (String) cfg.get('sourceNodeId');
    AIWorkflowDefinition.Node src = d.getNode(key);
    AIChangeSet.check(
      pr
        ? src?.type == 'publishChanges'
        : (src?.type == 'approval' &&
          src.config.get('changeSetSourceNodeId') instanceof String),
      'INVALID_SOURCE'
    );
    List<String> refs = new List<String>{ key };
    Set<String> allowed = new Set<String>{ 'sourceNodeId' };
    if (pr) {
      AIChangeSet.check(
        src.config.get('sourceNodeId') instanceof String,
        'INVALID_PUBLICATION'
      );
      allowed.addAll(
        new Set<String>{
          'draft',
          'titleTemplate',
          'descriptionTemplate',
          'contextNodeIds'
        }
      );
      AIChangeSet.check(
        !cfg.containsKey('draft') || cfg.get('draft') instanceof Boolean,
        'INVALID_DRAFT'
      );
      for (
        String field : new List<String>{
          'titleTemplate',
          'descriptionTemplate'
        }
      ) {
        String value = (String) cfg.get(field);
        AIChangeSet.check(
          value == null ||
          (value.length() <= (field == 'titleTemplate' ? 200 : 1500) &&
          !AIExecutionContext.containsSecret(value)),
          'INVALID_TEMPLATE'
        );
      }
      if (cfg.containsKey('contextNodeIds')) {
        for (Object item : (List<Object>) cfg.get('contextNodeIds')) {
          String ctx = (String) item;
          AIChangeSet.check(
            d.getNode(ctx)?.type == 'agent' &&
              !refs.contains(ctx) &&
              refs.size() <= 6,
            'INVALID_CONTEXT'
          );
          refs.add(ctx);
        }
      }
    }
    AIChangeSet.check(
      allowed.containsAll(cfg.keySet()),
      'INVALID_CONFIGURATION'
    );
    return refs;
  }
  public static void current(AIExecutionContext c) {
    AIChangeSet.check(AIRunService.activeAction(c), 'CLAIM_REQUIRED');
    AI_Run__c row = AIRunService.state(c.runId);
    AIChangeSet.check(
      !row.Cancellation_Requested__c &&
        row.Execution_Deadline__c > System.now() &&
        AIWorkflowDispatcher.owns(
          row,
          AIWorkflowDispatcher.attempt(c.claim.Execution_Key__c),
          c.claim.Execution_Token__c,
          (Id) c.claim.Async_Job_Id__c
        ),
      'STALE_ACTION'
    );
  }
  public AINodeResult execute(
    AIExecutionContext c,
    AIWorkflowDefinition.Node n
  ) {
    if (!AIPrecheck.enabled(n))
      return run(c, n);
    AINodeResult checked;
    try {
      // The check needs the base branch. A correction starts from the pull request.
      if (c.fix == null)
        checked = run(c, n);
    } catch (Exception e) {
      // No result of the check may stop the build.
      checked = null;
    }
    return AIPrecheck.conclude(c, n, checked);
  }
  private static AINodeResult run(
    AIExecutionContext c,
    AIWorkflowDefinition.Node n
  ) {
    try {
      current(c);
      List<String> refs = sources(c.workflow, n);
      if (n.type == 'runAutomatedTests' && n.config.get('inspect') == true)
        return AICiGate.execute(c, null);
      for (String key : refs)
        AIChangeSet.check(
          c.outputs.get(key)?.outcome ==
          (c.workflow.getNode(key).type == 'approval' ? 'approved' : 'success'),
          'MISSING_SOURCE'
        );
      Boolean pr =
        n.type == 'createPullRequest' ||
        n.type == 'runAutomatedTests';
      AIWorkflowDefinition.Node pub = pr ? c.workflow.getNode(refs[0]) : n;
      String gate = (String) pub.config.get('sourceNodeId');
      Id gateStep = c.outputs.get(gate)?.stepId;
      List<AI_Approval__c> rows = [
        SELECT Id, Step_Run__c
        FROM AI_Approval__c
        WHERE
          Run__c = :c.runId
          AND Step_Run__r.Node_Key__c = :gate
          AND Status__c = 'Approved'
        WITH USER_MODE
        ORDER BY Step_Run__r.Sequence__c DESC
        LIMIT 2
      ];
      AIChangeSet.check(
        !rows.isEmpty() &&
        (c.fix == null &&
          c.feedback == null
          ? rows.size() == 1
          : gateStep != null && rows[0].Step_Run__c == gateStep),
        'APPROVAL_REQUIRED'
      );
      return AIGitPublication.action(c, rows[0].Id, pub, pr);
    } catch (AIChangeSet.InvalidException e) {
      String code = e.getMessage();
      if (n.type == 'runAutomatedTests')
        return AICiGate.failure(c, code);
      if (
        new Set<String>{
            'TIMEOUT',
            'CALLOUT_FAILED',
            'SERVER_ERROR',
            'RATE_LIMITED'
          }
          .contains(code)
      ) {
        if (n.type == 'publishChanges') {
          // Hold the same publication attempt. Its protected state identifies the next phase.
          Integer count = Integer.valueOf(
            c.metadata.get('publicationRetries') ?? '0'
          );
          if (count < Math.min(c.maxRetries, 3)) {
            c.metadata.put('publicationRetries', String.valueOf(count + 1));
            c.metadata.put('publicationIssue', code);
            AINodeResult pause = new AINodeResult('success');
            pause.checkpoint = true;
            pause.delayMinutes = count + 1;
            return pause;
          }
        } else
          code = code == 'RATE_LIMITED'
            ? 'HTTP_429'
            : code == 'SERVER_ERROR' ? 'HTTP_503' : 'CONNECT_FAILED';
      }
      AINodeResult r = AINodeResult.failure(code, false);
      r.metadata.put('errorCode', code);
      if (AIGitPublication.attempted != null)
        r.publicationResult = AIPublicationGate.result(
          AIGitPublication.attempted,
          null,
          code
        );
      if (AIGitPull.retryDelay != null)
        r.metadata.put('retryAfter', String.valueOf(AIGitPull.retryDelay));
      return r;
    }
  }
}
