// Lets a person continue a failed run at the step that failed. Finished and
// approved steps stay. AIRunService.resume does the work.
public with sharing class AIRunContinuation {
  // Later the code of the project has usually moved on.
  public static final Integer DAYS = 7;
  private static final Integer MAX_ATTEMPTS = 10;
  // Problems of a connected service or a lost job. They can be gone the next time.
  private static final Set<String> TEMPORARY = new Set<String>{
    'TIMEOUT',
    'CALLOUT_FAILED',
    'SERVER_ERROR',
    'RATE_LIMITED',
    'NOT_FOUND_OR_HIDDEN',
    'FORBIDDEN',
    'UNAUTHORIZED',
    'EXECUTION_LOST',
    'DEADLINE',
    'PR_UNCONFIRMED_CHECK_GITHUB',
    'CI_TIMEOUT',
    'VALIDATION_INFRASTRUCTURE'
  };
  // An agent would stop at the same place again.
  private static final Set<String> LASTING = new Set<String>{
    'HUMAN_REQUIRED',
    'TOKEN_BUDGET',
    'TOOL_TOKEN_BUDGET',
    'CONTEXT_BUDGET',
    'CONTEXT_RESOURCE_LIMIT',
    'CHECKPOINT_LIMIT',
    'PROMPT_SIZE',
    'PROMPT_POLICY',
    'PROJECT_CHANGED',
    'TOOL_AUTH_CHANGED',
    'TOOL_CONTEXT_REQUIRED',
    'SENSITIVE_INSTRUCTIONS',
    'INSTRUCTION_BASELINE_MISMATCH',
    'STATE_MISMATCH',
    'INVALID_ATTEMPT'
  };
  // The run stopped between two steps.
  private static final Set<String> BETWEEN = new Set<String>{
    'DISPATCH_LOST',
    'CLAIM_MISSING',
    'DEADLINE'
  };
  public static Boolean allows(String nodeType, String code) {
    if (nodeType == 'agent')
      return !LASTING.contains(code);
    return AIGitAction.supports(nodeType) &&
      (TEMPORARY.contains(code) || AIRetryService.transientCode(code));
  }
  // Called when a step fails. The state before that step is the place to continue.
  public static Id save(Id runId, String contextJson) {
    String file = AIExecutionContext.fileOf(contextJson);
    return file == null
      ? AIExecutionContext.saveVersion(
          runId,
          contextJson,
          AIExecutionContext.STATE_TITLE,
          'run-state.txt'
        )
      : (Id) file;
  }
  public static AI_Step_Run__c lastStep(Id runId) {
    List<AI_Step_Run__c> steps = [
      SELECT
        Id,
        Node_Key__c,
        Node_Type__c,
        Sequence__c,
        Attempt_Number__c,
        Status__c,
        Error_Code__c
      FROM AI_Step_Run__c
      WHERE Run__c = :runId
      WITH USER_MODE
      ORDER BY Sequence__c DESC, Attempt_Number__c DESC
      LIMIT 1
    ];
    return steps.isEmpty() ? null : steps[0];
  }
  public static Boolean possible(AI_Run__c row, AI_Step_Run__c last) {
    if (
      row.Status__c != 'Failed' ||
      row.Cancellation_Requested__c ||
      row.Active_Execution_Key__c != null ||
      row.Completed_At__c == null ||
      row.Completed_At__c < System.now().addDays(-DAYS) ||
      last == null
    )
      return false;
    if (last.Status__c != 'Failed')
      return last.Status__c == 'Completed' &&
        BETWEEN.contains(row.Error_Details__c);
    return last.Attempt_Number__c < MAX_ATTEMPTS &&
      allows(last.Node_Type__c, last.Error_Code__c);
  }
  public static Boolean available(Id runId) {
    AI_Run__c row = AIRunService.state(runId);
    AI_Step_Run__c last = lastStep(runId);
    return possible(row, last) && point(row, last) != null;
  }
  // The saved state, ready to run the failed step again. Null if there is none.
  public static AIExecutionContext point(AI_Run__c row, AI_Step_Run__c last) {
    AIExecutionContext c = AIExecutionContext.load(row);
    if (c.resumePoint != null)
      c = AIExecutionContext.load(
        new AI_Run__c(
          Context_JSON__c = AIExecutionContext.pointer(c.resumePoint),
          Workflow_Snapshot__c = row.Workflow_Snapshot__c,
          Agent_Config_Snapshot__c = row.Agent_Config_Snapshot__c
        )
      );
    Boolean failed = last.Status__c == 'Failed';
    if (
      c.runId != row.Id ||
      c.currentNode == null ||
      c.sequence != last.Sequence__c - (failed ? 1 : 0) ||
      (failed && c.currentNode != last.Node_Key__c)
    )
      return null;
    c.resumePoint = null;
    c.conversation = null;
    c.gitRecoveries = 0;
    if (c.workflow.getNode(c.currentNode).type == 'runAutomatedTests')
      c.ci = null;
    for (
      String key : new List<String>{
        'errorCode',
        'usageUnknown',
        'publicationRetries',
        'publicationIssue'
      }
    )
      c.metadata.remove(key);
    c.metadata.put('continuedStep', failed ? String.valueOf(last.Id) : null);
    // Tokens of the failed attempt were used and stay counted.
    c.inputTokens = row.Input_Tokens__c?.intValue() ?? 0;
    c.outputTokens = row.Output_Tokens__c?.intValue() ?? 0;
    c.totalTokens = row.Total_Tokens__c?.intValue() ?? 0;
    return c;
  }
}
