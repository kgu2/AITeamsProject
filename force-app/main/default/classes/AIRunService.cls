public with sharing class AIRunService {
  @TestVisible
  private static AIExecutionContext active;
  private static AIExecutionContext saving;
  public static Boolean activeAction(AIExecutionContext c) {
    return active != null &&
      active === c &&
      c.claim != null &&
      AIGitAction.supports(c.claim.Node_Type__c);
  }
  public static Boolean activeToolCheckpoint(AIExecutionContext c) {
    return saving != null && saving === c;
  }
  public static Boolean activeToolStep(
    AIExecutionContext c,
    AI_Agent__c agent
  ) {
    return active != null &&
      active === c &&
      c.claim != null &&
      c.claim.Agent__c == agent.Id &&
      c.agents.get(c.workflow.getNode(c.currentNode).agentKey) === agent;
  }
  public static AIToolLoop.Snapshot toolSnapshot(AIToolTypes.Context ctx) {
    if (
      active == null ||
      active.claim == null ||
      active.repository == null ||
      active.repository.commitSha == null ||
      ctx.runId != active.runId ||
      ctx.stepRunId != active.claim.Id ||
      ctx.requirementId != active.requirement.Id ||
      ctx.projectId != active.repository.projectId ||
      ctx.agentId != active.claim.Agent__c
    )
      return null;
    return active.repository;
  }
  public static AIToolTypes.Result validationTool(
    AIToolExecutor.Invocation invocation
  ) {
    return AIWorkspaceValidation.request(
      active?.runId != null &&
        active.runId == invocation.runId &&
        active.claim?.Id == invocation.stepRunId
        ? active
        : null,
      (String) invocation.args.get('operation')
    );
  }
  private static final Integer RUN_HOURS = 2;
  private static Boolean changing = false;
  public static Boolean changingRequirement() {
    return changing || AIApprovalService.isRouting();
  }
  @TestVisible
  private static Boolean writing = false;
  public static Boolean isWriting() {
    return writing ||
      AIWorkflowDispatcher.isWriting() ||
      AIApprovalService.isRouting();
  }
  private static void writeRun(AI_Run__c row) {
    writing = true;
    try {
      if (row.Id == null)
        insert as user row;
      else
        update as user row;
    } finally {
      writing = false;
    }
  }
  private static AI_Requirement__c requirement(Id requirementId) {
    AI_Requirement__c q = [
      SELECT
        Id,
        Name,
        Description__c,
        Acceptance_Criteria__c,
        Additional_Context__c,
        Project__c,
        Priority__c,
        Workflow__c,
        Status__c,
        Submitted_By__c,
        Submitted_Date__c
      FROM AI_Requirement__c
      WHERE Id = :requirementId
      WITH USER_MODE
      FOR UPDATE
    ];
    return q;
  }
  public static Id initialize(Id requirementId) {
    return initialize(requirementId, null);
  }
  public static Id initialize(Id requirementId, Integer tokenCeiling) {
    AI_Requirement__c q = requirement(requirementId);
    if (
      q.Workflow__c == null ||
      !new Set<String>{ 'Draft', 'Submitted', 'Failed', 'Cancelled' }
        .contains(q.Status__c)
    )
      throw new AIExecutionContext.ExecutionException(
        'Select an available requirement and workflow.'
      );
    AI_Workflow__c w = [
      SELECT
        Id,
        Status__c,
        Is_Active__c,
        Definition_JSON__c,
        Max_Steps__c,
        Max_Retries__c,
        Developer_Key__c
      FROM AI_Workflow__c
      WHERE Id = :q.Workflow__c
      WITH USER_MODE
      FOR UPDATE
    ];
    if (
      w.Status__c != 'Published' ||
      !w.Is_Active__c ||
      !AIWorkflowValidator.validate(w).isValid
    )
      throw new AIExecutionContext.ExecutionException(
        'Workflow is unavailable or invalid.'
      );
    if (AIUsageBudget.spent(AIUsageBudget.read(q.Project__c)))
      throw new AIExecutionContext.ExecutionException(AIUsageBudget.SPENT);
    AIExecutionContext c = new AIExecutionContext();
    if (
      AIExecutionContext.containsSecret(JSON.serialize(q)) ||
      AIExecutionContext.containsSecret(w.Definition_JSON__c)
    )
      throw new AIExecutionContext.ExecutionException(
        'Remove embedded credentials before starting a run.'
      );
    c.workflow = AIWorkflowParser.parse(w.Definition_JSON__c);
    c.currentNode = c.workflow.startNode;
    c.requirement = q;
    c.maxSteps = w.Max_Steps__c.intValue();
    c.maxRetries = w.Max_Retries__c.intValue();
    c.maxTokens = AIOrchestrationEngine.tokenLimit(
      c.workflow.getNode(c.currentNode)
    );
    if (tokenCeiling != null) {
      if (tokenCeiling < 1)
        throw new AIExecutionContext.ExecutionException(
          'Token ceiling must be positive.'
        );
      c.maxTokens = Math.min(c.maxTokens, tokenCeiling);
    }
    c.metadata.put('version', w.Developer_Key__c);
    c.feedback = AIFeedback.configure(c.workflow);
    for (AIWorkflowDefinition.Node node : c.workflow.nodes)
      if (node.type == 'runAutomatedTests') {
        try {
          AICiConfig.Policy policy = AICiConfig.resolve(q.Project__c, node);
          if (AIPrecheck.enabled(node)) {
            c.precheck = new AIPrecheck.State();
            c.precheck.policy = policy;
          } else
            c.ciPolicy = policy;
          if (AIQualityGate.enabled(node))
            c.qa = AIQualityGate.configure(c.workflow, node);
          else if (!AIPrecheck.enabled(node))
            c.debugging = AIDebugCycle.configure(c.workflow, node);
          if (node.config.get('inspect') == true)
            c.repository = AIToolLoop.bind(q.Project__c);
        } catch (Exception e) {
          throw new AIExecutionContext.ExecutionException(
            'Configure the test workflow on the connected project. Check mode, correlation input and timeout.'
          );
        }
      }
    for (AIWorkflowDefinition.Node action : c.workflow.nodes)
      if (action.type == 'publishChanges') {
        try {
          AIProjectGitHubService.resolve(q.Project__c);
          if (!AIProjectGitHubService.editable(q.Project__c))
            throw new AIExecutionContext.ExecutionException(
              'Project editor required.'
            );
        } catch (Exception e) {
          throw new AIExecutionContext.ExecutionException(
            'Choose an editable project with a verified GitHub connection before publication.'
          );
        }
        c.metadata.put('traceInputs', 'true');
      }
    Set<String> keys = new Set<String>();
    for (AIWorkflowDefinition.Node n : c.workflow.nodes)
      if (n.type == 'agent')
        keys.add(n.agentKey);
    c.agents = new Map<String, AI_Agent__c>();
    for (AI_Agent__c a : [
      SELECT
        Id,
        Agent_Key__c,
        Is_Active__c,
        Agent_Role__c,
        System_Prompt__c,
        User_Prompt_Template__c,
        Provider__c,
        Model__c,
        Max_Output_Tokens__c,
        Output_Format__c,
        Output_Schema__c,
        Tool_Configuration__c
      FROM AI_Agent__c
      WHERE Agent_Key__c IN :keys AND Is_Active__c = TRUE
      WITH USER_MODE
    ]) {
      AgentExecutionService.validateConfiguration(a);
      AgentExecutionService.resolveDefaults(a);
      if (AIExecutionContext.containsSecret(JSON.serialize(a)))
        throw new AIExecutionContext.ExecutionException(
          'Remove embedded credentials from agent configuration.'
        );
      c.agents.put(a.Agent_Key__c, a);
      if (
        c.repository == null &&
        !AIToolRegistry.parse(a.Tool_Configuration__c).isEmpty()
      )
        c.repository = AIToolLoop.bind(q.Project__c);
    }
    if (keys != c.agents.keySet())
      throw new AIExecutionContext.ExecutionException(
        'Agent snapshot unavailable.'
      );
    Savepoint sp = Database.setSavepoint();
    try {
      if (q.Status__c == 'Draft') {
        q.Status__c = 'Submitted';
        q.Submitted_By__c = UserInfo.getUserId();
        q.Submitted_Date__c = System.now();
        sync(q.Id, q.Status__c);
      }
      AI_Run__c row = new AI_Run__c(
        Requirement__c = q.Id,
        Workflow__c = w.Id,
        Workflow_Snapshot__c = w.Definition_JSON__c,
        Status__c = 'In Progress',
        Started_At__c = System.now(),
        Last_Activity__c = System.now(),
        Execution_Deadline__c = System.now().addHours(RUN_HOURS),
        Current_Node_Key__c = c.currentNode,
        Max_Tokens__c = c.maxTokens,
        Input_Tokens__c = 0,
        Output_Tokens__c = 0,
        Total_Tokens__c = 0,
        Completed_Steps__c = 0
      );
      writeRun(row);
      c.runId = row.Id;
      writeRun(
        new AI_Run__c(
          Id = row.Id,
          Agent_Config_Snapshot__c = AIExecutionContext.store(
            row.Id,
            JSON.serialize(c.agents)
          ),
          Context_JSON__c = AIExecutionContext.store(row.Id, c.encode())
        )
      );
      sync(q.Id, 'In Progress');
      return row.Id;
    } catch (Exception e) {
      Database.rollback(sp);
      throw e;
    } finally {
      Database.releaseSavepoint(sp);
    }
  }
  private static void sync(Id requirementId, String status) {
    AI_Requirement__c patch = new AI_Requirement__c(
      Id = requirementId,
      Status__c = status
    );
    if (status == 'Submitted') {
      patch.Submitted_By__c = UserInfo.getUserId();
      patch.Submitted_Date__c = System.now();
    }
    changing = true;
    try {
      update as user patch;
    } finally {
      changing = false;
    }
  }
  public static AI_Run__c state(Id runId) {
    return [
      SELECT
        Id,
        Status__c,
        Requirement__c,
        Active_Execution_Key__c,
        Next_Execution_At__c,
        Execution_Deadline__c,
        Last_Activity__c,
        Workflow__c,
        Current_Node_Key__c,
        Context_JSON__c,
        Workflow_Snapshot__c,
        Agent_Config_Snapshot__c,
        Completed_Steps__c,
        Cancellation_Requested__c,
        Max_Tokens__c,
        Input_Tokens__c,
        Output_Tokens__c,
        Total_Tokens__c,
        Completed_At__c,
        Error_Details__c
      FROM AI_Run__c
      WHERE Id = :runId
      WITH USER_MODE
    ];
  }
  private static AI_Run__c lockRun(Id runId) {
    AI_Run__c row = [
      SELECT
        Id,
        Status__c,
        Requirement__c,
        Active_Execution_Key__c,
        Next_Execution_At__c,
        Execution_Deadline__c,
        Current_Node_Key__c,
        Completed_Steps__c,
        Cancellation_Requested__c
      FROM AI_Run__c
      WHERE Id = :runId
      WITH USER_MODE
      FOR UPDATE
    ];
    return row;
  }
  public static Boolean repairable(String code) {
    return new Set<String>{
        'FORBIDDEN',
        'UNAUTHORIZED',
        'NOT_FOUND_OR_HIDDEN',
        'PR_UNCONFIRMED_CHECK_GITHUB'
      }
      .contains(code);
  }
  public static void retryPull(Id runId, Id stepId) {
    AI_Run__c row = lockRun(runId);
    requireWrite(row);
    AIChangeSet.check(
      row.Status__c == 'Failed' &&
        !row.Cancellation_Requested__c &&
        row.Execution_Deadline__c > System.now() &&
        row.Active_Execution_Key__c == null,
      'RETRY_CLOSED'
    );
    requireLatest(row);
    AI_Step_Run__c step = [
      SELECT Id, Node_Key__c, Attempt_Number__c, Error_Code__c
      FROM AI_Step_Run__c
      WHERE
        Id = :stepId
        AND Run__c = :runId
        AND Sequence__c = :row.Completed_Steps__c
        AND Node_Type__c = 'createPullRequest'
        AND Status__c = 'Failed'
      WITH USER_MODE
    ];
    AIExecutionContext c = AIExecutionContext.load(state(runId));
    AIWorkflowDefinition.Node action = c.workflow.getNode(step.Node_Key__c);
    AIChangeSet.check(
      c.runId == runId &&
        c.sequence == row.Completed_Steps__c &&
        c.currentNode == null &&
        action?.type == 'createPullRequest' &&
        repairable(step.Error_Code__c) &&
        c.outputs.get(action.id)?.stepId == stepId &&
        step.Attempt_Number__c <= c.maxRetries &&
        step.Attempt_Number__c < 999,
      'INVALID_RETRY'
    );
    AIGitPublication.authorizeRetry(c, action);
    c.outputs.remove(action.id);
    c.metadata.remove('errorCode');
    c.metadata.put('continuedStep', String.valueOf(stepId));
    c.sequence--;
    c.currentNode = action.id;
    reopen(row, c, row.Execution_Deadline__c);
  }
  private static void requireLatest(AI_Run__c row) {
    AI_Requirement__c q = requirement(row.Requirement__c);
    AI_Run__c latest = [
      SELECT Id
      FROM AI_Run__c
      WHERE Requirement__c = :q.Id
      WITH USER_MODE
      ORDER BY CreatedDate DESC, Id DESC
      LIMIT 1
    ];
    AIChangeSet.check(
      q.Status__c == 'Failed' && latest.Id == row.Id,
      'RUN_SUPERSEDED'
    );
  }
  // The same run goes on, so its approvals and results stay valid.
  private static void reopen(
    AI_Run__c row,
    AIExecutionContext c,
    Datetime deadline
  ) {
    Savepoint sp = Database.setSavepoint();
    try {
      writeRun(
        new AI_Run__c(
          Id = row.Id,
          Status__c = 'In Progress',
          Current_Node_Key__c = c.currentNode,
          Completed_Steps__c = c.sequence,
          Completed_At__c = null,
          Error_Details__c = null,
          Next_Execution_At__c = null,
          Last_Activity__c = System.now(),
          Execution_Deadline__c = deadline,
          Context_JSON__c = AIExecutionContext.store(row.Id, c.encode())
        )
      );
      sync(row.Requirement__c, 'In Progress');
      AIWorkflowDispatcher.start(row.Id);
    } catch (Exception e) {
      Database.rollback(sp);
      throw e;
    } finally {
      Database.releaseSavepoint(sp);
    }
  }
  // Continues a failed run at the step that failed. See AIRunContinuation.
  public static void resume(Id runId) {
    requireWrite(lockRun(runId));
    AI_Run__c row = state(runId);
    AI_Step_Run__c last = AIRunContinuation.lastStep(runId);
    AIChangeSet.check(AIRunContinuation.possible(row, last), 'RETRY_CLOSED');
    requireLatest(row);
    AIExecutionContext c = AIRunContinuation.point(row, last);
    AIChangeSet.check(
      c != null && (c.repository == null || AIToolLoop.current(c.repository)),
      'RETRY_CLOSED'
    );
    AIChangeSet.check(
      !AIUsageBudget.spent(AIUsageBudget.read(c.requirement.Project__c)),
      AIUsageBudget.CODE
    );
    reopen(row, c, System.now().addHours(RUN_HOURS));
  }
  public static void requestCancellation(Id runId) {
    AI_Run__c row = lockRun(runId);
    if (row.Status__c == 'Waiting for Approval') {
      AICancellationService.cancel(runId);
      return;
    }
    if (row.Status__c != 'In Progress')
      return;
    requireWrite(row);
    writeRun(new AI_Run__c(Id = runId, Cancellation_Requested__c = true));
  }
  public static void requireWrite(AI_Run__c row) {
    Set<Id> records = new Set<Id>{ row.Id, row.Requirement__c };
    Id actor = UserInfo.getUserId();
    for (UserRecordAccess access : [
      SELECT RecordId, HasEditAccess
      FROM UserRecordAccess
      WHERE UserId = :actor AND RecordId IN :records
      WITH USER_MODE
    ]) {
      if (access.HasEditAccess)
        records.remove(access.RecordId);
    }
    if (
      !records.isEmpty() ||
      !AI_Run__c.SObjectType.getDescribe(SObjectDescribeOptions.DEFERRED)
        .isUpdateable() ||
      !AI_Step_Run__c.SObjectType.getDescribe(SObjectDescribeOptions.DEFERRED)
        .isCreateable() ||
      !AI_Requirement__c.Status__c.getDescribe().isUpdateable()
    )
      throw new AIExecutionContext.ExecutionException(
        'Run and requirement edit access and step creation access required.'
      );
    for (
      String key : 'Status__c Current_Node_Key__c Completed_Steps__c Input_Tokens__c Output_Tokens__c Total_Tokens__c Error_Details__c Completed_At__c Context_JSON__c Last_Activity__c Next_Execution_At__c Active_Execution_Key__c Cancellation_Requested__c'
        .split(' ')
    ) {
      if (
        !AI_Run__c.SObjectType.getDescribe(SObjectDescribeOptions.DEFERRED)
          .fields.getMap()
          .get(key)
          .getDescribe()
          .isUpdateable()
      )
        throw new AIExecutionContext.ExecutionException(
          'Run field update access required.'
        );
    }
    for (
      String key : 'Run__c Node_Key__c Node_Type__c Agent__c Sequence__c Attempt_Number__c Execution_Key__c Status__c Outcome__c Input__c Output__c Started_At__c Completed_At__c Input_Tokens__c Output_Tokens__c Total_Tokens__c Error_Details__c Async_Job_Id__c Execution_Token__c Error_Code__c Is_Retryable__c Next_Retry_At__c Last_Activity__c'
        .split(' ')
    ) {
      Schema.DescribeFieldResult field = AI_Step_Run__c.SObjectType.getDescribe(
          SObjectDescribeOptions.DEFERRED
        )
        .fields.getMap()
        .get(key)
        .getDescribe();
      if (!field.isCreateable() || !field.isUpdateable())
        throw new AIExecutionContext.ExecutionException(
          'Step field creation access required.'
        );
    }
  }
  public static String advance(Id runId) {
    return executeClaim(runId, null, null, null);
  }
  public static String executeClaim(
    Id runId,
    String executionKey,
    String token,
    Id job
  ) {
    AI_Run__c row = state(runId);
    Boolean asyncClaim = executionKey != null;
    AI_Step_Run__c claim;
    if (asyncClaim) {
      if (!AIWorkflowDispatcher.executing(job))
        return row.Status__c;
      claim = AIWorkflowDispatcher.attempt(executionKey);
      if (!AIWorkflowDispatcher.owns(row, claim, token, job))
        return row.Status__c;
    } else if (
      row.Active_Execution_Key__c != null ||
      row.Next_Execution_At__c != null
    )
      throw new AIExecutionContext.ExecutionException('Run already scheduled.');
    if (row.Status__c != 'In Progress')
      throw new AIExecutionContext.ExecutionException('Run is not active.');
    AI_Requirement__c accessible = [
      SELECT Id, Project__c, Workflow__c
      FROM AI_Requirement__c
      WHERE Id = :row.Requirement__c
      WITH USER_MODE
    ];
    requireWrite(row);
    if (AIWorkflowDispatcher.stopIfNeeded(row))
      return state(runId).Status__c;
    AIExecutionContext c = AIExecutionContext.load(row);
    if (
      c.runId != runId ||
      c.requirement.Id != accessible.Id ||
      c.sequence != row.Completed_Steps__c ||
      !c.currentNode.equals(row.Current_Node_Key__c) ||
      c.totalTokens != row.Total_Tokens__c ||
      c.maxTokens != row.Max_Tokens__c
    )
      throw new AIExecutionContext.ExecutionException('Run context mismatch.');
    AIWorkflowDefinition.Node n = c.workflow.getNode(c.currentNode);
    if (
      !row.Cancellation_Requested__c &&
      n?.type == 'agent' &&
      Limits.getDmlStatements() > 0
    )
      throw new AIExecutionContext.ExecutionException(
        'Process agent nodes in a fresh transaction.'
      );
    Datetime started = System.now();
    AINodeResult r;
    c.claim = claim;
    if (!row.Cancellation_Requested__c) {
      if (
        c.repository != null &&
        (accessible.Project__c != c.repository.projectId ||
        accessible.Workflow__c != row.Workflow__c ||
        c.requirement.Project__c != accessible.Project__c)
      )
        r = AIToolLoop.failure(c.conversation, 'PROJECT_CHANGED');
      else {
        active = c;
        try {
          Boolean resumable = c.conversation?.phase == 'Tools';
          AIUsageBudget.unsaved = 0;
          r = AIOrchestrationEngine.evaluate(c);
          while (AIToolLoop.more(c, r, started, resumable)) {
            c.inputTokens += r.inputTokens;
            c.outputTokens += r.outputTokens;
            c.totalTokens += r.totalTokens;
            AIUsageBudget.unsaved += r.totalTokens;
            r = AIOrchestrationEngine.evaluate(c);
          }
        } finally {
          active = null;
        }
      }
    }
    // No DML or row locks before the handler's possible HTTP call.
    AI_Run__c fresh = lockRun(runId);
    if (fresh.Status__c != 'In Progress') {
      if (fresh.Status__c == 'Cancelled')
        recordLateResult(c, token, job);
      return fresh.Status__c;
    }
    if (asyncClaim) {
      claim = AIWorkflowDispatcher.attempt(executionKey);
      if (!AIWorkflowDispatcher.owns(fresh, claim, token, job))
        return fresh.Status__c;
    } else if (
      fresh.Active_Execution_Key__c != null ||
      fresh.Next_Execution_At__c != null
    )
      throw new AIExecutionContext.ExecutionException('Run already scheduled.');
    if (AIWorkflowDispatcher.stopIfNeeded(fresh)) {
      recordLateResult(c, token, job);
      return state(runId).Status__c;
    }
    if (
      fresh.Completed_Steps__c != c.sequence ||
      fresh.Current_Node_Key__c != c.currentNode
    )
      throw new AIExecutionContext.ExecutionException('Stale step.');
    Savepoint sp = Database.setSavepoint();
    try {
      if (r?.publication != null) {
        saving = c;
        try {
          AIGitPublication.checkpoint(c, r.publication);
        } finally {
          saving = null;
        }
      }
      if (r?.checkpoint == true) {
        if (r.implementationPatch != null)
          AIWorkspaceValidation.checkpoint(c, r);
        c.inputTokens += r.inputTokens;
        c.outputTokens += r.outputTokens;
        c.totalTokens += r.totalTokens;
        saving = c;
        try {
          AIWorkflowDispatcher.continueStep(c, r.delayMinutes);
        } finally {
          saving = null;
        }
        return 'In Progress';
      }
      if (r?.waiting == true) {
        if (n.type != 'approval')
          throw new AIExecutionContext.ExecutionException('Unsupported wait.');
        AI_Step_Run__c step = new AI_Step_Run__c(
          Id = claim?.Id,
          Run__c = runId,
          Node_Key__c = n.id,
          Node_Type__c = n.type,
          Sequence__c = c.sequence + 1,
          Attempt_Number__c = claim?.Attempt_Number__c ?? 1,
          Execution_Key__c = claim?.Execution_Key__c ??
            AIWorkflowDispatcher.key(runId, n.id, c.sequence + 1, 1),
          Status__c = 'Waiting for Approval',
          Started_At__c = started,
          Last_Activity__c = System.now(),
          Input_Tokens__c = 0,
          Output_Tokens__c = 0,
          Total_Tokens__c = 0,
          Async_Job_Id__c = null,
          Execution_Token__c = null,
          Is_Retryable__c = false
        );
        writing = true;
        try {
          if (claim == null)
            insert as user step;
          else
            update as user step;
        } finally {
          writing = false;
        }
        Id approvalId;
        saving = c;
        try {
          approvalId = AIApprovalNodeHandler.open(c, n, step);
        } finally {
          saving = null;
        }
        writeRun(
          new AI_Run__c(
            Id = runId,
            Status__c = 'Waiting for Approval',
            Active_Execution_Key__c = 'approval:' + approvalId,
            Next_Execution_At__c = null,
            Last_Activity__c = System.now(),
            Execution_Deadline__c = null
          )
        );
        return 'Waiting for Approval';
      }
      AI_Run__c patch = new AI_Run__c(
        Id = runId,
        Status__c = 'In Progress',
        Last_Activity__c = System.now(),
        Active_Execution_Key__c = null,
        Next_Execution_At__c = null
      );
      if (fresh.Cancellation_Requested__c)
        patch.Status__c = 'Cancelled';
      if (r != null) {
        if (c.externalReceipt != null)
          r.metadata.put('receipt', c.externalReceipt);
        if (
          n?.type == 'publishChanges' &&
          c.metadata.containsKey('publicationRetries')
        )
          r.metadata.put(
            'publicationRetries',
            c.metadata.get('publicationRetries')
          );
        Datetime retryAt = asyncClaim
          ? AIRetryService.eligible(
              r,
              claim.Attempt_Number__c.intValue(),
              Math.min(998, c.maxRetries)
            )
          : null;
        if (retryAt >= fresh.Execution_Deadline__c)
          retryAt = null;
        if (
          AIGitAction.supports(n?.type) &&
          r.status == 'Failed' &&
          r.nextNode == null &&
          retryAt == null
        )
          r.fatal = true;
        if (c.revision != null) {
          r.metadata.put('revisionNumber', String.valueOf(c.revision.ordinal));
          if (c.revision.approvalId != null)
            r.metadata.put(
              'previousApprovalId',
              String.valueOf(c.revision.approvalId)
            );
          r.output.revisionNumber = c.revision.ordinal;
          if (retryAt == null && r.status != 'Completed')
            r.fatal = true;
        }
        if (n?.type == 'agent' && r.status == 'Completed')
          r.output.reviewed = c.proposalInputs();
        if (
          c.fix != null &&
          n?.type == 'agent' &&
          r.status == 'Completed' &&
          (c.fix.analyzing || c.fix.reviewers.contains(n.id)) &&
          (String.isBlank(r.output.text) ||
          r.output.text.trim().startsWithIgnoreCase('HUMAN_REQUIRED'))
        ) {
          r.fatal = true;
          r.nextNode = null;
          r.error = 'Correction requires human investigation.';
          r.metadata.put('errorCode', 'HUMAN_REQUIRED');
        }
        if (c.qa != null && retryAt == null)
          AIQualityGate.prepare(c, r);
        if (c.feedback != null && retryAt == null)
          AIFeedback.prepare(c, r);
        persistStep(c, n, r, started, claim, retryAt);
        if (r.status == 'Completed')
          AISharedFiles.collect(c);
        c.conversation = null;
        c.inputTokens += r.inputTokens;
        c.outputTokens += r.outputTokens;
        c.totalTokens += r.totalTokens;
        if (retryAt == null) {
          if (c.revision != null) {
            c.revision = null;
            r.metadata.remove('previousApprovalId');
            r.metadata.remove('revisionNumber');
          }
          c.metadata.putAll(r.metadata);
          c.sequence++;
          c.addOutput(c.currentNode, r.output);
          AIPrecheck.record(c, r);
          if (c.qa != null)
            AIQualityGate.record(c, r);
          if (c.debugging != null)
            AIDebugCycle.record(
              c,
              r,
              claim?.Started_At__c ?? started,
              fresh.Cancellation_Requested__c
            );
          if (c.feedback != null)
            AIFeedback.record(c, r, fresh.Cancellation_Requested__c);
          if (
            n?.type == 'runAutomatedTests' &&
            r.nextNode != null &&
            r.status == 'Failed' &&
            AIRemediation.enabled(n) &&
            !r.fatal &&
            !fresh.Cancellation_Requested__c
          ) {
            AIRemediation.begin(c);
          } else if (
            c.fix?.analyzing == true &&
            n?.id == c.fix.analyzer &&
            !r.fatal &&
            r.status == 'Completed'
          ) {
            c.fix.latest().analysisVersion = r.output.versionId;
            c.outputs.remove(n.id);
            c.fix.analyzing = false;
            c.currentNode = c.fix.producer;
          } else
            c.currentNode = r.nextNode;
        } else
          patch.Next_Execution_At__c = retryAt;
        patch.Completed_Steps__c = c.sequence;
        patch.Input_Tokens__c = c.inputTokens;
        patch.Output_Tokens__c = c.outputTokens;
        patch.Total_Tokens__c = c.totalTokens;
        if (retryAt == null && r.error != null)
          patch.Error_Details__c = (n?.type == 'runAutomatedTests' &&
            r.nextNode != null &&
            AIRemediation.enabled(n))
            ? null
            : r.error;
        if (!fresh.Cancellation_Requested__c) {
          if (r.fatal)
            patch.Status__c = 'Failed';
          else if (r.terminal)
            patch.Status__c = r.outcome;
        }
      }
      if (patch.Status__c != 'In Progress') {
        if (
          patch.Status__c == 'Failed' &&
          asyncClaim &&
          r.status == 'Failed' &&
          AIRunContinuation.allows(n?.type, r.metadata.get('errorCode'))
        )
          c.resumePoint = AIRunContinuation.save(runId, row.Context_JSON__c);
        c.currentNode = null;
        patch.Completed_At__c = System.now();
        sync(row.Requirement__c, patch.Status__c);
        if (
          patch.Status__c == 'Failed' &&
          patch.Error_Details__c == null &&
          row.Error_Details__c == null
        )
          patch.Error_Details__c = 'Failed terminal outcome.';
      }
      patch.Current_Node_Key__c = c.currentNode;
      patch.Context_JSON__c = AIExecutionContext.store(runId, c.encode());
      writeRun(patch);
      if (asyncClaim && patch.Status__c == 'In Progress')
        AIWorkflowDispatcher.start(runId);
      return patch.Status__c;
    } catch (Exception e) {
      Database.rollback(sp);
      throw e;
    } finally {
      Database.releaseSavepoint(sp);
    }
  }
  // Store only observed results on the exact stopped job. Never advance its run.
  private static void recordLateResult(
    AIExecutionContext c,
    String token,
    Id job
  ) {
    if (c.externalReceipt == null || c.claim == null)
      return;
    AI_Step_Run__c stopped = AIWorkflowDispatcher.attempt(
      c.claim.Execution_Key__c
    );
    if (
      stopped?.Id != c.claim.Id ||
      (Id) stopped.Async_Job_Id__c != job ||
      !stopped.Execution_Token__c.equals(token) ||
      !new Set<String>{ 'Cancelled', 'Failed' }.contains(stopped.Status__c)
    )
      return;
    writing = true;
    try {
      update as user new AI_Step_Run__c(
        Id = stopped.Id,
        Output__c = JSON.serialize(
          new Map<String, Object>{
            'result' => new Map<String, String>{ 'text' => c.externalReceipt }
          }
        )
      );
    } finally {
      writing = false;
    }
  }
  private static void persistStep(
    AIExecutionContext c,
    AIWorkflowDefinition.Node n,
    AINodeResult r,
    Datetime started,
    AI_Step_Run__c claim,
    Datetime retryAt
  ) {
    if (
      r.output.text != null &&
      (AIGitAction.supports(n?.type) ||
      ((c.fix != null || c.feedback != null) && n?.type == 'agent') ||
      r.output.proposalHash != null ||
      r.output.text.length() > 32000)
    ) {
      if (c.feedback != null)
        r.output.digest = AIChangeSet.hash(r.output.text);
      r.output.versionId = AIExecutionContext.saveVersion(
        c.runId,
        r.output.text
      );
      r.output.text = null;
    }
    if (c.feedback != null)
      r.output.basis = AIFeedback.basis(c, c.currentNode);
    if (
      r.implementationPatch != null &&
      r.status == 'Completed' &&
      r.outcome == 'success' &&
      n?.type == 'runAutomatedTests'
    ) {
      Id patchVersion = AIExecutionContext.saveVersion(
        c.runId,
        r.implementationPatch,
        'Verified implementation',
        'implementation.patch'
      );
      r.metadata.put('implementationVersionId', String.valueOf(patchVersion));
    }
    if (r.publicationResult != null)
      r.metadata.put(
        'publicationResultVersionId',
        String.valueOf(AIPublicationGate.save(c.runId, r.publicationResult))
      );
    AI_Step_Run__c step = new AI_Step_Run__c(
      Id = claim?.Id,
      Run__c = c.runId,
      Node_Key__c = c.currentNode,
      Node_Type__c = n?.type,
      Agent__c = c.agents.get(n?.agentKey)?.Id,
      Sequence__c = c.sequence + 1,
      Attempt_Number__c = claim?.Attempt_Number__c ?? 1,
      Execution_Key__c = claim?.Execution_Key__c ??
        (AIWorkflowDispatcher.key(c.runId, c.currentNode, c.sequence + 1, 1) +
        (c.revision == null ? '' : ':revision:' + c.revision.ordinal)),
      Last_Activity__c = System.now(),
      Next_Retry_At__c = retryAt,
      Is_Retryable__c = AIRetryService.transientCode(
        r.metadata.get('errorCode')
      ),
      Error_Code__c = r.status == 'Failed'
        ? (r.metadata.get('errorCode') ?? 'NODE_FAILURE')
        : null,
      Status__c = r.status,
      Outcome__c = r.metadata.get('precheck') ?? r.outcome,
      Input__c = AIExecutionContext.store(
        c.runId,
        r.input ??
          JSON.serialize(new Map<String, Object>{ 'node' => c.currentNode })
      ),
      Output__c = AIExecutionContext.store(
        c.runId,
        JSON.serialize(
          new Map<String, Object>{
            'result' => r.output,
            'metadata' => r.metadata
          }
        )
      ),
      Started_At__c = claim?.Started_At__c ?? started,
      Completed_At__c = System.now(),
      Input_Tokens__c = c.conversation?.input ?? r.inputTokens,
      Output_Tokens__c = c.conversation?.output ?? r.outputTokens,
      Total_Tokens__c = c.conversation?.total ?? r.totalTokens,
      Error_Details__c = r.error
    );
    if (c.conversation != null) {
      step.Tool_Trace__c = c.conversation.trace(c, r);
      step.Started_At__c = claim.Started_At__c;
    } else if (n?.type == 'agent' && c.repository != null) {
      AIToolLoop.State audit = new AIToolLoop.State();
      audit.phase = r.status;
      audit.instructionStatus = 'NO_TOOL_CONTEXT';
      audit.input = r.inputTokens;
      audit.output = r.outputTokens;
      audit.total = r.totalTokens;
      audit.estimatedInput = Integer.valueOf(
        r.metadata.get('estimatedInputTokens') ?? '0'
      );
      step.Tool_Trace__c = audit.trace(c, r);
    }
    writing = true;
    try {
      if (claim == null)
        insert as user step;
      else
        update as user step;
      if (n?.type == 'agent' || AIGitAction.supports(n?.type))
        r.output.stepId = step.Id;
    } finally {
      writing = false;
    }
  }
}
