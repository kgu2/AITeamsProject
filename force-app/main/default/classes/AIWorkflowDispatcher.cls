public with sharing class AIWorkflowDispatcher {
  private static Boolean writing = false;
  public static Boolean isWriting() {
    return writing;
  }
  @TestVisible
  private static Boolean simulate = false;
  public static Boolean executing(Id job) {
    return simulate ||
      (job != null &&
      job == AIWorkflowExecutionQueueable.runningJob);
  }
  @TestVisible
  private static Datetime testTime;
  public static Datetime clockNow() {
    return testTime ?? System.now();
  }
  private static void save(AI_Run__c patch, AI_Step_Run__c step) {
    writing = true;
    try {
      if (step != null) {
        if (step.Id == null)
          insert as user step;
        else
          update as user step;
      }
      patch.Last_Activity__c = clockNow();
      update as user patch;
    } finally {
      writing = false;
    }
  }
  public static String key(
    Id runId,
    String node,
    Integer seq,
    Integer attempt
  ) {
    return String.valueOf(runId) + ':' + node + ':' + seq + ':' + attempt;
  }
  private static AI_Run__c locked(Id runId) {
    AI_Run__c row = [
      SELECT
        Id,
        Status__c,
        Requirement__c,
        Completed_Steps__c,
        Current_Node_Key__c,
        Cancellation_Requested__c,
        Active_Execution_Key__c,
        Next_Execution_At__c,
        Execution_Deadline__c,
        Last_Activity__c
      FROM AI_Run__c
      WHERE Id = :runId
      WITH USER_MODE
      FOR UPDATE
    ];
    AIRunService.requireWrite(row);
    return row;
  }
  public static Boolean canChain() {
    if (Limits.getQueueableJobs() >= Limits.getLimitQueueableJobs())
      return false;
    if (!System.isQueueable())
      return true;
    return AsyncInfo.getCurrentQueueableStackDepth() <
      (AsyncInfo.hasMaxStackDepth()
        ? AsyncInfo.getMaximumQueueableStackDepth()
        : 5);
  }
  @TestVisible
  private static Boolean failEnqueue = false;
  private static Id enqueue(Queueable work, Id runId) {
    if (failEnqueue)
      throw new AIExecutionContext.ExecutionException('Enqueue failed.');
    if (simulate)
      return runId;
    if (System.isQueueable())
      return System.enqueueJob(work);
    AsyncOptions opts = new AsyncOptions();
    // Steps, tokens and time limit every run. Depth only has to outlast them, or
    // the run waits for the hourly recovery job. One agent can need over 16 jobs.
    opts.MaximumQueueableStackDepth = 1000;
    return System.enqueueJob(work, opts);
  }
  public static void start(Id runId) {
    AI_Run__c row = locked(runId);
    if (row.Status__c != 'In Progress' || row.Active_Execution_Key__c != null)
      return;
    if (stopIfNeeded(row))
      return;
    Integer delay = 0;
    if (row.Next_Execution_At__c > clockNow()) {
      // Only the finishing worker schedules a delayed child. Repeated external starts are inert.
      if (AIWorkflowExecutionQueueable.runningJob == null || !canChain())
        return;
      Long millis = row.Next_Execution_At__c.getTime() - clockNow().getTime();
      if (millis > 600000)
        return;
      delay = Math.max(1, Integer.valueOf((millis + 59999) / 60000));
    }
    if (delay == 0 && claimNow(row))
      return;
    Savepoint sp = Database.setSavepoint();
    try {
      AI_Run__c patch = new AI_Run__c(
        Id = runId,
        Next_Execution_At__c = clockNow()
      );
      if (canChain()) {
        AIWorkflowDispatchQueueable dispatch = new AIWorkflowDispatchQueueable(
          runId
        );
        Id job = delay > 0
          ? System.enqueueJob(dispatch, delay)
          : enqueue(dispatch, runId);
        patch.Active_Execution_Key__c = 'dispatch:' + job;
        patch.Next_Execution_At__c = delay > 0
          ? row.Next_Execution_At__c
          : null;
      }
      save(patch, null);
    } catch (Exception e) {
      Database.rollback(sp);
      throw e;
    } finally {
      Database.releaseSavepoint(sp);
    }
  }
  // A finished step claims the next one itself, which saves one queued job. On any
  // problem nothing is changed and the separate dispatch job is used.
  private static Boolean claimNow(AI_Run__c row) {
    Id job = AIWorkflowExecutionQueueable.runningJob;
    if (
      job == null ||
      !canChain() ||
      Limits.getLimitQueries() - Limits.getQueries() < 40 ||
      Limits.getLimitCpuTime() - Limits.getCpuTime() < 15000 ||
      Limits.getLimitHeapSize() - Limits.getHeapSize() < 5000000
    )
      return false;
    Savepoint sp = Database.setSavepoint();
    try {
      save(
        new AI_Run__c(
          Id = row.Id,
          Active_Execution_Key__c = 'dispatch:' + job,
          Next_Execution_At__c = null
        ),
        null
      );
      claim(row.Id, job);
      return true;
    } catch (Exception ignored) {
      Database.rollback(sp);
      return false;
    } finally {
      Database.releaseSavepoint(sp);
    }
  }
  public static AI_Step_Run__c attempt(String executionKey) {
    List<AI_Step_Run__c> steps = [
      SELECT
        Id,
        Run__c,
        Node_Key__c,
        Sequence__c,
        Attempt_Number__c,
        Execution_Key__c,
        Execution_Token__c,
        Agent__c,
        Status__c,
        Async_Job_Id__c,
        Started_At__c,
        Node_Type__c
      FROM AI_Step_Run__c
      WHERE Execution_Key__c = :executionKey
      WITH USER_MODE
      LIMIT 1
    ];
    return steps.isEmpty() ? null : steps[0];
  }
  public static Boolean owns(
    AI_Run__c row,
    AI_Step_Run__c step,
    String token,
    Id job
  ) {
    return job != null &&
      row.Status__c == 'In Progress' &&
      step != null &&
      step.Run__c == row.Id &&
      step.Status__c == 'Queued' &&
      step.Execution_Key__c.equals(row.Active_Execution_Key__c) &&
      step.Execution_Token__c.equals(token) &&
      (Id) step.Async_Job_Id__c == job &&
      step.Sequence__c == row.Completed_Steps__c + 1 &&
      step.Node_Key__c.equals(row.Current_Node_Key__c);
  }
  public static void continueStep(AIExecutionContext c, Integer delay) {
    if (!AIRunService.activeToolCheckpoint(c))
      throw new AIExecutionContext.ExecutionException('Invalid checkpoint.');
    handoff(c, delay, null);
  }
  private static void handoff(
    AIExecutionContext c,
    Integer delay,
    String recovery
  ) {
    AIToolLoop.State s = c.conversation;
    String token = EncodingUtil.convertToHex(Crypto.generateAesKey(128));
    Id job;
    Datetime due = clockNow().addMinutes(delay);
    if (canChain()) {
      AIWorkflowExecutionQueueable work = new AIWorkflowExecutionQueueable(
        c.runId,
        c.claim.Execution_Key__c,
        token
      );
      job = delay > 0 && !simulate
        ? System.enqueueJob(work, delay)
        : enqueue(work, c.runId);
    }
    if (recovery != null && s != null)
      s.events.add(recovery);
    save(
      new AI_Run__c(
        Id = c.runId,
        Context_JSON__c = AIExecutionContext.store(c.runId, c.encode()),
        Input_Tokens__c = c.inputTokens,
        Output_Tokens__c = c.outputTokens,
        Total_Tokens__c = c.totalTokens,
        Next_Execution_At__c = job == null ? due : null
      ),
      new AI_Step_Run__c(
        Id = c.claim.Id,
        Async_Job_Id__c = job == null ? null : String.valueOf(job),
        Execution_Token__c = token,
        Last_Activity__c = clockNow(),
        Next_Retry_At__c = delay > 0 ? due : null,
        Input_Tokens__c = s?.input ?? 0,
        Output_Tokens__c = s?.output ?? 0,
        Total_Tokens__c = s?.total ?? 0,
        Tool_Trace__c = s?.trace(c, null)
      )
    );
  }
  public static void claim(Id runId, Id job) {
    AI_Run__c row = locked(runId);
    if (
      row.Status__c != 'In Progress' ||
      !matchesDispatch(row.Active_Execution_Key__c, job) ||
      stopIfNeeded(row)
    )
      return;
    if (!canChain()) {
      save(
        new AI_Run__c(
          Id = runId,
          Active_Execution_Key__c = null,
          Next_Execution_At__c = clockNow()
        ),
        null
      );
      return;
    }
    AI_Run__c snapshot = AIRunService.state(runId);
    AIExecutionContext c = AIExecutionContext.load(snapshot);
    AIWorkflowDefinition.Node node = AITransitionService.current(c);
    AINodeHandlerRegistry.resolve(node.type);
    if (
      !node.id.equals(row.Current_Node_Key__c) ||
      c.sequence != row.Completed_Steps__c ||
      c.runId != runId ||
      c.maxTokens != snapshot.Max_Tokens__c ||
      c.totalTokens != snapshot.Total_Tokens__c
    ) {
      finish(row, 'STATE_MISMATCH', null);
      return;
    }
    Integer seq = c.sequence + 1;
    List<AI_Step_Run__c> prior = [
      SELECT Id, Attempt_Number__c, Next_Retry_At__c, Status__c
      FROM AI_Step_Run__c
      WHERE Run__c = :runId AND Sequence__c = :seq AND Execution_Key__c != NULL
      WITH USER_MODE
      ORDER BY Attempt_Number__c DESC
      LIMIT 1
    ];
    Integer numberOfAttempt = 1;
    if (!prior.isEmpty()) {
      AI_Step_Run__c last = prior[0];
      // A person continued the run after this attempt.
      Boolean continued =
        c.metadata.get('continuedStep') == String.valueOf(last.Id);
      if (
        last.Status__c != 'Failed' ||
        (!continued &&
        (last.Next_Retry_At__c == null ||
        last.Attempt_Number__c > c.maxRetries)) ||
        last.Attempt_Number__c >= 999
      ) {
        finish(row, 'INVALID_ATTEMPT', null);
        return;
      }
      if (!continued && last.Next_Retry_At__c > clockNow()) {
        save(
          new AI_Run__c(
            Id = runId,
            Active_Execution_Key__c = null,
            Next_Execution_At__c = last.Next_Retry_At__c
          ),
          null
        );
        return;
      }
      numberOfAttempt = last.Attempt_Number__c.intValue() + 1;
    }
    String executionKey = key(runId, node.id, seq, numberOfAttempt);
    if (c.revision != null)
      executionKey += ':revision:' + c.revision.ordinal;
    String token = EncodingUtil.convertToHex(Crypto.generateAesKey(128));
    Savepoint sp = Database.setSavepoint();
    try {
      Id executionJob = enqueue(
        new AIWorkflowExecutionQueueable(runId, executionKey, token),
        runId
      );
      AI_Step_Run__c step = new AI_Step_Run__c(
        Run__c = runId,
        Node_Key__c = node.id,
        Node_Type__c = node.type,
        Agent__c = c.agents.get(node.agentKey)?.Id,
        Sequence__c = seq,
        Attempt_Number__c = numberOfAttempt,
        Status__c = 'Queued',
        Execution_Key__c = executionKey,
        Execution_Token__c = token,
        Async_Job_Id__c = String.valueOf(executionJob),
        Last_Activity__c = clockNow(),
        Started_At__c = clockNow()
      );
      save(
        new AI_Run__c(
          Id = runId,
          Active_Execution_Key__c = executionKey,
          Next_Execution_At__c = null
        ),
        step
      );
    } catch (Exception e) {
      Database.rollback(sp);
      throw e;
    } finally {
      Database.releaseSavepoint(sp);
    }
  }
  // enqueueJob can return a 15-character ID while QueueableContext returns 18.
  @TestVisible
  private static Boolean matchesDispatch(String marker, Id job) {
    return marker != null &&
      (marker.startsWith('dispatch:') || marker.startsWith('recover:')) &&
      (Id) marker.substringAfter(':') == job;
  }
  public static Boolean stopIfNeeded(AI_Run__c row) {
    if (
      !row.Cancellation_Requested__c &&
      row.Execution_Deadline__c != null &&
      row.Execution_Deadline__c > clockNow()
    )
      return false;
    reconcile(row.Id, null, null, null, false);
    return true;
  }
  private static void finish(AI_Run__c row, String code, AI_Step_Run__c step) {
    Boolean cancel = code == 'CANCELLED';
    String status = cancel ? 'Cancelled' : 'Failed';
    AI_Run__c patch = new AI_Run__c(
      Id = row.Id,
      Status__c = status,
      Cancellation_Requested__c = cancel,
      Completed_At__c = clockNow(),
      Error_Details__c = cancel ? null : code,
      Active_Execution_Key__c = null,
      Next_Execution_At__c = null,
      Current_Node_Key__c = null
    );
    if (step != null) {
      step = new AI_Step_Run__c(
        Id = step.Id,
        Status__c = status,
        Last_Activity__c = clockNow(),
        Completed_At__c = clockNow(),
        Error_Code__c = code,
        Error_Details__c = code,
        Is_Retryable__c = false
      );
    }
    Savepoint sp = Database.setSavepoint();
    try {
      save(patch, step);
      writing = true;
      try {
        update as user new AI_Requirement__c(
          Id = row.Requirement__c,
          Status__c = status
        );
      } finally {
        writing = false;
      }
    } catch (Exception e) {
      Database.rollback(sp);
      throw e;
    } finally {
      Database.releaseSavepoint(sp);
    }
  }
  public static void reconcile(
    Id runId,
    String expected,
    String token,
    Id failedJob,
    Boolean cancel
  ) {
    reconcile(runId, expected, token, failedJob, cancel, false);
  }
  public static void reconcile(
    Id runId,
    String expected,
    String token,
    Id failedJob,
    Boolean cancel,
    Boolean regexLimit
  ) {
    AI_Run__c row = locked(runId);
    if (row.Status__c == 'Waiting for Approval') {
      if (cancel)
        AIApprovalService.cancelApproval(
          (Id) row.Active_Execution_Key__c.substringAfter(':')
        );
      return;
    }
    if (row.Status__c != 'In Progress')
      return;
    String active = row.Active_Execution_Key__c;
    Boolean dispatch =
      active != null &&
      (active.startsWith('dispatch:') || active.startsWith('recover:'));
    AI_Step_Run__c step = active == null || dispatch ? null : attempt(active);
    if (
      failedJob != null &&
      (active != expected || !owns(row, step, token, failedJob))
    )
      return;
    Id jobId = dispatch
      ? (Id) active.substringAfter(':')
      : (Id) step?.Async_Job_Id__c;
    if (
      cancel ||
      row.Cancellation_Requested__c ||
      row.Execution_Deadline__c == null ||
      row.Execution_Deadline__c <= clockNow()
    ) {
      finish(
        row,
        cancel || row.Cancellation_Requested__c ? 'CANCELLED' : 'DEADLINE',
        step
      );
      if (jobId != null)
        AICancellationService.abortQueued(jobId);
      return;
    }
    if (active == null) {
      if (
        row.Next_Execution_At__c != null &&
        row.Next_Execution_At__c <= clockNow()
      )
        start(runId);
      return;
    }
    if (step != null && jobId == null && row.Next_Execution_At__c != null) {
      if (row.Next_Execution_At__c <= clockNow() && canChain()) {
        AIExecutionContext resume = AIExecutionContext.load(
          AIRunService.state(runId)
        );
        if (
          !AIGitAction.supports(step.Node_Type__c) &&
          resume.conversation?.stepId != step.Id
        ) {
          finish(row, 'STATE_MISMATCH', step);
          return;
        }
        resume.claim = step;
        handoff(resume, 0, 'Resumed saved checkpoint');
      }
      return;
    }
    if (failedJob == null && AIRecoveryService.isLive(jobId)) {
      save(new AI_Run__c(Id = runId), null);
      return;
    }
    if (failedJob == null && row.Last_Activity__c > clockNow().addMinutes(-5))
      return;
    // A lost read can be resumed. An uncertain model request must never be replayed.
    if (step?.Node_Type__c == 'agent' && step.Status__c == 'Queued') {
      AIExecutionContext resume = AIExecutionContext.load(
        AIRunService.state(runId)
      );
      if (
        resume.conversation?.stepId == step.Id &&
        resume.conversation.phase == 'Tools' &&
        resume.conversation.recoveries < 2
      ) {
        resume.claim = step;
        resume.conversation.recoveries++;
        handoff(resume, 1, 'Resuming interrupted read');
        return;
      }
    }
    if (
      AIGitAction.supports(step?.Node_Type__c) && step.Status__c == 'Queued'
    ) {
      AIExecutionContext resume = AIExecutionContext.load(
        AIRunService.state(runId)
      );
      if ((resume.gitRecoveries ?? 0) < 2) {
        resume.gitRecoveries = (resume.gitRecoveries ?? 0) + 1;
        if (
          step.Node_Type__c == 'runAutomatedTests' &&
          resume.ci?.phase == 'DISPATCHING'
        ) {
          resume.ci.phase = 'WAITING_FOR_RUN';
          resume.ci.problem = 'CI_DISPATCH_UNCONFIRMED';
        }
        if (step.Node_Type__c == 'createPullRequest')
          resume.reconcileOnly = resume.pullNonce != null;
        resume.claim = step;
        handoff(resume, 1, null);
        return;
      }
    }
    // Never replay an uncertain call. Dispatch jobs do no model work.
    if (dispatch && active.startsWith('dispatch:') && canChain()) {
      Savepoint sp = Database.setSavepoint();
      try {
        Id replacement = enqueue(new AIWorkflowDispatchQueueable(runId), runId);
        save(
          new AI_Run__c(
            Id = runId,
            Active_Execution_Key__c = 'recover:' + replacement
          ),
          null
        );
      } catch (Exception e) {
        Database.rollback(sp);
        throw e;
      } finally {
        Database.releaseSavepoint(sp);
      }
      return;
    }
    finish(
      row,
      dispatch
        ? 'DISPATCH_LOST'
        : step == null
            ? 'CLAIM_MISSING'
            : step.Node_Type__c == 'agent'
                ? (regexLimit && failedJob != null
                    ? 'REGEX_LIMIT_OUTCOME_UNKNOWN'
                    : 'EXTERNAL_OUTCOME_UNKNOWN')
                : 'EXECUTION_LOST',
      step
    );
  }
}
