public with sharing class AIRunMonitoringService {
  @TestVisible
  private static Integer pageSize = 20;
  private static final String BASE = ' FROM AI_Run__c WHERE Workflow__c != null AND Requirement__c != null AND Status__c != null';
  private static final String QUEUE = '(Active_Execution_Key__c = null OR Active_Execution_Key__c LIKE \'dispatch:%\' OR Active_Execution_Key__c LIKE \'recover:%\')';
  private static String phase(AI_Run__c r) {
    if (r.Status__c != 'In Progress')
      return r.Status__c;
    if (r.Next_Execution_At__c != null)
      return 'Waiting';
    String k = r.Active_Execution_Key__c;
    return k == null ||
      k.startsWith('dispatch:') ||
      k.startsWith('recover:')
      ? 'Queued'
      : 'Running';
  }
  public static Map<String, Object> dashboard() {
    Map<String, Integer> counts = new Map<String, Integer>{
      'Completed' => 0,
      'Failed' => 0,
      'Cancelled' => 0,
      'Waiting for Approval' => 0,
      'Rejected' => 0,
      'In Progress' => 0
    };
    Decimal tokens;
    Integer total = 0;
    for (AggregateResult a : [
      SELECT Status__c, COUNT(Id) qty, SUM(Total_Tokens__c) usageSum
      FROM AI_Run__c
      WHERE Workflow__c != NULL AND Requirement__c != NULL AND Status__c != NULL
      WITH USER_MODE
      GROUP BY Status__c
    ]) {
      Integer num = (Integer) a.get('qty');
      counts.put((String) a.get('Status__c'), num);
      total += num;
      if (a.get('usageSum') != null)
        tokens = (tokens ?? 0) + (Decimal) a.get('usageSum');
    }
    String active = BASE + ' AND Status__c=\'In Progress\'';
    counts.put(
      'Waiting',
      Database.countQueryWithBinds(
        'SELECT COUNT()' + active + ' AND Next_Execution_At__c != null',
        new Map<String, Object>(),
        AccessLevel.USER_MODE
      )
    );
    counts.put(
      'Queued',
      Database.countQueryWithBinds(
        'SELECT COUNT()' +
          active +
          ' AND Next_Execution_At__c = null AND ' +
          QUEUE,
        new Map<String, Object>(),
        AccessLevel.USER_MODE
      )
    );
    counts.put(
      'Running',
      Math.max(
        0,
        counts.get('In Progress') - counts.get('Waiting') - counts.get('Queued')
      )
    );
    Integer terminal =
      total -
      counts.get('In Progress') -
      counts.get('Waiting for Approval');
    Decimal elapsed = 0;
    Integer samples = 0;
    for (AI_Run__c r : [
      SELECT Completed_At__c, Started_At__c
      FROM AI_Run__c
      WHERE
        Workflow__c != NULL
        AND Requirement__c != NULL
        AND Status__c = 'Completed'
        AND Completed_At__c != NULL
        AND Started_At__c != NULL
      WITH USER_MODE
      ORDER BY Completed_At__c DESC
      LIMIT 500
    ]) {
      elapsed += r.Completed_At__c.getTime() - r.Started_At__c.getTime();
      samples++;
    }
    return new Map<String, Object>{
      'counts' => counts,
      'total' => total,
      'tokens' => tokens,
      'samples' => samples,
      'seconds' => samples == 0 ? null : (elapsed / 1000 / samples).setScale(1),
      'rate' => terminal == 0
        ? null
        : (100.0 * counts.get('Completed') / terminal).setScale(1)
    };
  }
  public static List<AI_Workflow__c> workflows() {
    return [
      SELECT Id, Name, Version__c
      FROM AI_Workflow__c
      WHERE Id IN (SELECT Workflow__c FROM AI_Run__c WHERE Status__c != NULL)
      WITH USER_MODE
      ORDER BY Name
      LIMIT 500
    ];
  }
  public static Map<String, Object> page(
    String term,
    String status,
    Id workflowId,
    Date startDay,
    Date endDay,
    Boolean byStart,
    Datetime beforeTime,
    Id beforeId
  ) {
    String sortField = byStart == true ? 'Started_At__c' : 'CreatedDate';
    String query =
      'SELECT Id,Name,CreatedDate,Requirement__r.Name,Workflow__r.Name,Workflow__r.Version__c,Status__c,Current_Node_Key__c,Completed_Steps__c,Started_At__c,Completed_At__c,Total_Tokens__c,Next_Execution_At__c,Active_Execution_Key__c' +
      BASE;
    Map<String, Object> binds = new Map<String, Object>{
      'term' => '%' +
      (term ?? '') +
      '%',
      'status' => status,
      'workflowId' => workflowId,
      'beforeTime' => beforeTime,
      'beforeId' => beforeId
    };
    if (String.isNotBlank(term))
      query += ' AND (Name LIKE :term OR Requirement__r.Name LIKE :term)';
    if (String.isNotBlank(status))
      query += ' AND Status__c=:status';
    if (workflowId != null)
      query += ' AND Workflow__c=:workflowId';
    if (startDay != null) {
      binds.put(
        'lo',
        Datetime.newInstance(startDay, Time.newInstance(0, 0, 0, 0))
      );
      query += ' AND Started_At__c>=:lo';
    }
    if (endDay != null) {
      binds.put(
        'hi',
        Datetime.newInstance(endDay.addDays(1), Time.newInstance(0, 0, 0, 0))
      );
      query += ' AND Started_At__c<:hi';
    }
    if (beforeId != null)
      query +=
        ' AND (' +
        sortField +
        ' < :beforeTime OR (' +
        sortField +
        ' = :beforeTime AND Id < :beforeId))';
    List<AI_Run__c> rows = Database.queryWithBinds(
      query +
        ' ORDER BY ' +
        sortField +
        ' DESC,Id DESC LIMIT ' +
        (pageSize + 1),
      binds,
      AccessLevel.USER_MODE
    );
    Boolean more = rows.size() > pageSize;
    if (more)
      rows.remove(pageSize);
    Set<Id> ids = new Map<Id, AI_Run__c>(rows).keySet();
    Map<Id, Integer> retries = new Map<Id, Integer>();
    if (!ids.isEmpty())
      for (AggregateResult a : [
        SELECT Run__c, COUNT(Id) qty
        FROM AI_Step_Run__c
        WHERE Run__c IN :ids AND Attempt_Number__c > 1
        WITH USER_MODE
        GROUP BY Run__c
      ])
        retries.put((Id) a.get('Run__c'), (Integer) a.get('qty'));
    Map<Id, String> phases = new Map<Id, String>();
    for (AI_Run__c r : rows) {
      phases.put(r.Id, phase(r));
      r.Active_Execution_Key__c = null;
    }
    return new Map<String, Object>{
      'rows' => rows,
      'more' => more,
      'retries' => retries,
      'phases' => phases
    };
  }
  @TestVisible
  private static String safe(String value) {
    if (String.isBlank(value))
      return value;
    String lower = value.toLowerCase();
    return AIExecutionContext.containsSecret(value) ||
      AIExecutionContext.matchesSensitive(
        lower,
        Pattern.compile(
          'authorization"?(?:\\s*=|\\s*:(?![*][*]\\s)|:[*][*]\\s+(?:basic|bearer)\\s)|(?:cookie|session[_-]?id|refresh[_-]?token)"?\\s*[:=]|authorization\\s+(?:basic|bearer)\\s'
        ),
        false
      ) ||
      lower.contains('set-cookie:') ||
      lower.contains('x-api-key')
      ? 'Sensitive content withheld'
      : value;
  }
  @TestVisible
  private static String failure(String value) {
    if (String.isBlank(value))
      return null;
    if (
      AIChangeSet.guidance.values().contains(value) ||
      new Set<String>{
          'CANCELLED',
          'DEADLINE',
          'STATE_MISMATCH',
          'INVALID_ATTEMPT',
          'EXTERNAL_OUTCOME_UNKNOWN',
          'Failed terminal outcome.',
          'Workflow token budget exceeded.',
          'Insufficient workflow token budget.',
          'Provider usage unavailable.',
          AIContextBudget.REQUIRED,
          AIContextBudget.RESOURCES,
          'Repository execution stopped. Review the tool trace and configuration.',
          'Model output rejected by artifact policy.',
          'Correction requires human investigation.'
        }
        .contains(value) ||
      Pattern.matches(
        '(Automatic revision|Developer correction) stopped\\. [A-Z_]{1,80}\\. Human review required\\.|Independent QA (Failed|Blocked)\\. Review the execution report\\.|Insufficient workflow token budget\\. Remaining: -?[0-9]+, estimated input with overhead: [0-9]+, minimum output: 16\\. No request sent\\.|Workflow token budget exceeded\\. Provider reported [0-9]+ tokens with -?[0-9]+ remaining\\.',
        value
      )
    )
      return value;
    return 'Execution error. Review the attempt code and workflow configuration.';
  }
  private static AI_Run__c visible(Id runId) {
    return [
      SELECT Id, Status__c, Requirement__c, Cancellation_Requested__c
      FROM AI_Run__c
      WHERE
        Id = :runId
        AND Workflow__c != NULL
        AND Requirement__c != NULL
        AND Status__c != NULL
      WITH USER_MODE
    ];
  }
  public static void cancel(Id runId) {
    AI_Run__c r = visible(runId);
    if (
      (r.Status__c == 'In Progress' || r.Status__c == 'Waiting for Approval') &&
      !r.Cancellation_Requested__c
    )
      AICancellationService.cancel(runId);
  }
  // Salesforce sends an Apex class without annotated fields to the browser as
  // an empty object, and reports no error. Maps and lists arrive complete.
  private static Object plain(Object state) {
    return JSON.deserializeUntyped(JSON.serialize(state));
  }
  public static Map<String, Object> detail(Id runId, Boolean includePlan) {
    AI_Run__c r = [
      SELECT
        Id,
        Name,
        Requirement__c,
        Requirement__r.Name,
        Workflow__r.Name,
        Workflow__r.Version__c,
        Status__c,
        Current_Node_Key__c,
        Completed_Steps__c,
        Started_At__c,
        Completed_At__c,
        Input_Tokens__c,
        Output_Tokens__c,
        Total_Tokens__c,
        Max_Tokens__c,
        Next_Execution_At__c,
        Active_Execution_Key__c,
        Execution_Deadline__c,
        Cancellation_Requested__c,
        Error_Details__c
      FROM AI_Run__c
      WHERE
        Id = :runId
        AND Workflow__c != NULL
        AND Requirement__c != NULL
        AND Status__c != NULL
      WITH USER_MODE
    ];
    r.Error_Details__c = failure(r.Error_Details__c);
    Map<String, Object> result = new Map<String, Object>{
      'run' => r,
      'phase' => phase(r),
      'retries' => [
        SELECT COUNT()
        FROM AI_Step_Run__c
        WHERE Run__c = :runId AND Attempt_Number__c > 1
        WITH USER_MODE
      ]
    };
    r.Active_Execution_Key__c = null;
    if (
      (r.Status__c == 'In Progress' || r.Status__c == 'Waiting for Approval') &&
      !r.Cancellation_Requested__c
    ) {
      try {
        AIRunService.requireWrite(r);
        result.put('canCancel', true);
      } catch (Exception ignored) {
        result.put('canCancel', false);
      }
    }
    if (includePlan == true) {
      AI_Run__c snap = [
        SELECT Workflow_Snapshot__c, Context_JSON__c
        FROM AI_Run__c
        WHERE Id = :runId
        WITH USER_MODE
      ];
      AIWorkflowDefinition plan = AIWorkflowParser.parse(
        snap.Workflow_Snapshot__c
      );
      AIExecutionContext c = AIExecutionContext.decode(
        AIExecutionContext.restore(snap.Context_JSON__c)
      );
      result.put('baseline', AIContextTrace.baseline(c));
      if (c.debugging != null)
        result.put('debugging', plain(c.debugging));
      if (c.qa != null)
        result.put('qa', plain(c.qa));
      if (c.feedback != null)
        result.put('feedback', plain(AIFeedback.view(c)));
      List<Object> nodes = new List<Object>();
      for (AIWorkflowDefinition.Node n : plan.nodes)
        nodes.add(
          new Map<String, Object>{
            'id' => n.id,
            'label' => safe(n.label),
            'type' => n.type,
            'agent' => n.agentKey,
            'targets' => n.transitions.values()
          }
        );
      result.put(
        'plan',
        new Map<String, Object>{
          'nodes' => nodes,
          'version' => c.metadata.get('version'),
          'steps' => c.maxSteps,
          'retries' => c.maxRetries
        }
      );
    }
    result.putAll(attemptPage(runId, 1000000, 1000));
    result.put('publication', publication(runId));
    List<AI_Step_Run__c> latest = [
      SELECT Tool_Trace__c, Status__c, Node_Key__c
      FROM AI_Step_Run__c
      WHERE Run__c = :runId AND Node_Type__c = 'agent'
      WITH USER_MODE
      ORDER BY Sequence__c DESC, Attempt_Number__c DESC
      LIMIT 1
    ];
    if (!latest.isEmpty() && latest[0].Tool_Trace__c != null) {
      result.put('toolTrace', latest[0].Tool_Trace__c);
      result.put('toolNode', latest[0].Node_Key__c);
      result.put('toolStatus', latest[0].Status__c);
    }
    return result;
  }
  // Recorded result of the latest workflow publication step. No callout.
  private static Map<String, Object> publication(Id runId) {
    for (AI_Step_Run__c s : [
      SELECT Node_Type__c, Output__c
      FROM AI_Step_Run__c
      WHERE
        Run__c = :runId
        AND Node_Type__c IN ('publishChanges', 'createPullRequest')
        AND Status__c IN ('Completed', 'Failed')
      WITH USER_MODE
      ORDER BY Sequence__c DESC, Attempt_Number__c DESC
      LIMIT 5
    ]) {
      if (s.Output__c == null)
        continue;
      Map<String, Object> meta = (Map<String, Object>) ((Map<String, Object>) JSON.deserializeUntyped(
          s.Output__c
        ))
        .get('metadata');
      Id version = (Id) meta?.get('publicationResultVersionId');
      List<ContentVersion> files = [
        SELECT VersionData
        FROM ContentVersion
        WHERE Id = :version
        WITH USER_MODE
      ];
      if (version == null || files.isEmpty())
        continue;
      AIPublicationGate.Outcome o = (AIPublicationGate.Outcome) JSON.deserialize(
        files[0].VersionData.toString(),
        AIPublicationGate.Outcome.class
      );
      Map<String, Object> result = new Map<String, Object>{
        'status' => o.status,
        'branch' => o.publicationBranch,
        'commit' => o.commitSha,
        'number' => o.pullNumber,
        'url' => o.pullUrl,
        'error' => o.error
      };
      // A later status refresh can record a merge or close made on GitHub.
      if (meta.get('pull') != null) {
        AIGitPull.Result pull = (AIGitPull.Result) JSON.deserialize(
          (String) meta.get('pull'),
          AIGitPull.Result.class
        );
        result.put('pullStatus', pull.status);
        result.put('checked', pull.synced);
      }
      return result;
    }
    return null;
  }
  @TestVisible
  private static Integer attemptLimit = 100;
  public static Map<String, Object> older(Id runId, Id beforeStep) {
    visible(runId);
    AI_Step_Run__c cursorRow = [
      SELECT Sequence__c, Attempt_Number__c
      FROM AI_Step_Run__c
      WHERE Run__c = :runId AND Id = :beforeStep
      WITH USER_MODE
    ];
    return attemptPage(
      runId,
      cursorRow.Sequence__c,
      cursorRow.Attempt_Number__c
    );
  }
  private static Map<String, Object> attemptPage(
    Id runId,
    Decimal seq,
    Decimal numberBefore
  ) {
    Map<String, Object> result = new Map<String, Object>();
    Integer fetch = attemptLimit + 1;
    List<AI_Step_Run__c> attempts = [
      SELECT
        Id,
        Node_Key__c,
        Node_Type__c,
        Sequence__c,
        Attempt_Number__c,
        Status__c,
        Outcome__c,
        Started_At__c,
        Completed_At__c,
        Next_Retry_At__c,
        Is_Retryable__c,
        Error_Code__c,
        Input_Tokens__c,
        Output_Tokens__c,
        Total_Tokens__c,
        Async_Job_Id__c,
        Execution_Key__c
      FROM AI_Step_Run__c
      WHERE
        Run__c = :runId
        AND (Sequence__c < :seq
        OR (Sequence__c = :seq
        AND Attempt_Number__c < :numberBefore))
      WITH USER_MODE
      ORDER BY Sequence__c DESC, Attempt_Number__c DESC
      LIMIT :fetch
    ];
    result.put('truncated', attempts.size() > attemptLimit);
    if (attempts.size() > attemptLimit)
      attempts.remove(attemptLimit);
    result.put('attempts', attempts);
    return result;
  }
  @TestVisible
  private static void artifact(
    Map<String, Object> result,
    String key,
    Id versionId
  ) {
    if (versionId == null)
      return;
    List<ContentVersion> files = [
      SELECT Id, ContentDocumentId, ContentSize, Title
      FROM ContentVersion
      WHERE Id = :versionId
      WITH USER_MODE
      LIMIT 1
    ];
    if (!files.isEmpty())
      result.put(key + 'File', files[0]);
  }
  public static Map<String, Object> inspect(Id runId, Id stepId) {
    visible(runId);
    AI_Step_Run__c s = [
      SELECT
        Agent__r.Name,
        Sequence__c,
        Node_Type__c,
        Status__c,
        Attempt_Number__c,
        Error_Code__c,
        Input__c,
        Output__c,
        Error_Details__c,
        Node_Key__c,
        Tool_Trace__c
      FROM AI_Step_Run__c
      WHERE Id = :stepId AND Run__c = :runId
      WITH USER_MODE
    ];
    Map<String, Object> result = new Map<String, Object>{
      'error' => failure(s.Error_Details__c),
      'toolTrace' => s.Tool_Trace__c,
      'agent' => s.Agent__r?.Name
    };
    AI_Run__c snap = [
      SELECT
        Agent_Config_Snapshot__c,
        Workflow_Snapshot__c,
        Context_JSON__c,
        Status__c,
        CreatedById,
        Execution_Deadline__c
      FROM AI_Run__c
      WHERE Id = :runId
      WITH USER_MODE
    ];
    AIWorkflowDefinition.Node node = AIWorkflowParser.parse(
        snap.Workflow_Snapshot__c
      )
      .getNode(s.Node_Key__c);
    String agentKey = node?.agentKey;
    AIExecutionContext context = String.isBlank(snap.Context_JSON__c)
      ? null
      : AIExecutionContext.decode(
          AIExecutionContext.restore(snap.Context_JSON__c)
        );
    Boolean analysisPass = false;
    if (context?.fix != null) {
      result.put('correction', 'Original implementation');
      for (AIRemediation.Cycle h : context.fix.history)
        if (s.Sequence__c >= h.firstSequence) {
          analysisPass = s.Sequence__c == h.firstSequence;
          result.put(
            'correction',
            'Correction ' +
              h.ordinal +
              (analysisPass ? ' - failure analysis' : '') +
              ' | Parent ' +
              h.parent +
              ' | PR #' +
              context.fix.pull.prNumber +
              ' | Failed CI ' +
              h.externalRun
          );
        }
    }
    AIExecutionContext.NodeOutput latest = context?.outputs?.get(s.Node_Key__c);
    if (
      s.Node_Type__c == 'agent' &&
      s.Status__c == 'Completed' &&
      !analysisPass &&
      context?.outputs != null &&
      (latest == null || (latest.stepId != null && latest.stepId != stepId))
    )
      result.put('superseded', true);
    if (
      context?.feedback != null &&
      (s.Node_Type__c == 'approval' || AIGitAction.supports(s.Node_Type__c)) &&
      new Set<String>{ 'Completed', 'Failed' }.contains(s.Status__c) &&
      latest?.stepId != stepId
    )
      result.put('superseded', true);
    if (AIGitAction.supports(s.Node_Type__c)) {
      result.put('sourceNode', node.config.get('sourceNodeId'));
      result.put('recoveryCount', context.gitRecoveries ?? 0);
      result.put(
        'publicationRetries',
        context.metadata.get('publicationRetries')
      );
      if (
        s.Node_Type__c == 'createPullRequest' &&
        snap.Status__c == 'Failed' &&
        snap.CreatedById == UserInfo.getUserId() &&
        latest?.stepId == stepId &&
        AIRunService.repairable(s.Error_Code__c) &&
        s.Attempt_Number__c <= context.maxRetries &&
        snap.Execution_Deadline__c > System.now()
      )
        result.put('canRetryPull', true);
      if (s.Status__c == 'Failed' || s.Status__c == 'Cancelled') {
        String code = s.Error_Code__c;
        result.put(
          'error',
          s.Node_Type__c == 'runAutomatedTests'
            ? 'Check the CI status, classification and pinned workflow. Later attempts show any correction. External execution is never cancelled.'
            : AIPublicationGate.guidance.containsKey(code)
                ? AIPublicationGate.guidance.get(code)
                : code == 'FORBIDDEN' ||
                    code == 'UNAUTHORIZED'
                    ? 'Check repository access and token permissions. A PR retry reuses the published commit.'
                    : code == 'PR_UNCONFIRMED_CHECK_GITHUB'
                        ? 'Inspect GitHub. Retry will only search for the existing PR.'
                        : 'Inspect the feature branch and any existing PR before resubmitting. No rollback was attempted.'
        );
      }
    }

    if (agentKey != null) {
      Map<String, AI_Agent__c> agents = (Map<String, AI_Agent__c>) JSON.deserialize(
        AIExecutionContext.restore(snap.Agent_Config_Snapshot__c),
        Map<String, AI_Agent__c>.class
      );
      AI_Agent__c a = agents.get(agentKey);
      result.put('provider', safe(a?.Provider__c));
      result.put('model', safe(a?.Model__c));
      result.put('key', agentKey);
    }
    if (s.Input__c != null && s.Input__c.startsWith('{"contentVersionId":'))
      artifact(
        result,
        'input',
        (Id) ((Map<String, Object>) JSON.deserializeUntyped(s.Input__c))
          .get('contentVersionId')
      );
    else
      result.put('input', safe(s.Input__c));
    if (s.Output__c != null) {
      Map<String, Object> envelope = (Map<String, Object>) JSON.deserializeUntyped(
        s.Output__c
      );
      if (envelope.containsKey('contentVersionId'))
        artifact(result, 'output', (Id) envelope.get('contentVersionId'));
      else {
        Map<String, Object> payload = (Map<String, Object>) envelope.get(
          'result'
        );
        Map<String, Object> meta = (Map<String, Object>) envelope.get(
          'metadata'
        );
        if (meta != null) {
          result.put('receipt', meta.get('receipt'));
          result.put(
            'publicationResult',
            meta.get('publicationResultVersionId')
          );
          result.put('previousApproval', meta.get('previousApprovalId'));
        }
        if (payload != null) {
          result.put('revision', payload.get('revisionNumber'));
          result.put('versionId', payload.get('versionId'));
          if (payload.get('reviewed') != null)
            result.put(
              'reviewed',
              JSON.serializePretty(payload.get('reviewed'))
            );
          result.put(
            'output',
            safe((String) payload.get('text') ?? JSON.serializePretty(payload))
          );
          artifact(result, 'output', (Id) payload.get('versionId'));
        }
      }
    }
    return result;
  }
}
