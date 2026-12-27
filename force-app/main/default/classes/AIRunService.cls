public with sharing class AIRunService {
  private static Boolean writing = false;
  public static Boolean isWriting() {
    return writing;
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
    AI_Requirement__c q = requirement(requirementId);
    if (q.Workflow__c == null || q.Status__c == 'In Progress')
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
    c.metadata.put('version', w.Developer_Key__c);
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
      if (
        String.isNotBlank(a.Tool_Configuration__c) ||
        String.isNotBlank(a.Output_Schema__c) ||
        (!String.isBlank(a.Output_Format__c) && a.Output_Format__c != 'Text')
      )
        throw new AIExecutionContext.ExecutionException(
          'Unsupported agent configuration.'
        );
      AgentExecutionService.resolveDefaults(a);
      if (AIExecutionContext.containsSecret(JSON.serialize(a)))
        throw new AIExecutionContext.ExecutionException(
          'Remove embedded credentials from agent configuration.'
        );
      c.agents.put(a.Agent_Key__c, a);
    }
    if (keys != c.agents.keySet())
      throw new AIExecutionContext.ExecutionException(
        'Agent snapshot unavailable.'
      );
    Savepoint sp = Database.setSavepoint();
    try {
      AI_Run__c row = new AI_Run__c(
        Requirement__c = q.Id,
        Workflow__c = w.Id,
        Workflow_Snapshot__c = w.Definition_JSON__c,
        Status__c = 'In Progress',
        Started_At__c = System.now(),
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
    }
  }
  private static void sync(Id requirementId, String status) {
    update as user new AI_Requirement__c(
      Id = requirementId,
      Status__c = status
    );
  }
  public static AI_Run__c state(Id runId) {
    return [
      SELECT
        Id,
        Status__c,
        Requirement__c,
        Workflow__c,
        Current_Node_Key__c,
        Context_JSON__c,
        Workflow_Snapshot__c,
        Agent_Config_Snapshot__c,
        Completed_Steps__c,
        Cancellation_Requested__c,
        Max_Tokens__c,
        Total_Tokens__c,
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
        Current_Node_Key__c,
        Completed_Steps__c,
        Cancellation_Requested__c
      FROM AI_Run__c
      WHERE Id = :runId
      WITH USER_MODE
      FOR UPDATE
    ];
    if (row.Status__c != 'In Progress')
      throw new AIExecutionContext.ExecutionException('Run is not active.');
    return row;
  }
  public static void requestCancellation(Id runId) {
    AI_Run__c row = lockRun(runId);
    requireWrite(row);
    writeRun(new AI_Run__c(Id = runId, Cancellation_Requested__c = true));
  }
  private static void requireWrite(AI_Run__c row) {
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
      !AI_Run__c.SObjectType.getDescribe().isUpdateable() ||
      !AI_Step_Run__c.SObjectType.getDescribe().isCreateable() ||
      !AI_Requirement__c.Status__c.getDescribe().isUpdateable()
    )
      throw new AIExecutionContext.ExecutionException(
        'Run and requirement edit access and step creation access required.'
      );
    for (
      String key : 'Status__c Current_Node_Key__c Completed_Steps__c Input_Tokens__c Output_Tokens__c Total_Tokens__c Error_Details__c Completed_At__c Context_JSON__c'
        .split(' ')
    ) {
      if (
        !AI_Run__c.SObjectType.getDescribe()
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
      String key : 'Run__c Node_Key__c Node_Type__c Agent__c Sequence__c Attempt_Number__c Execution_Key__c Status__c Outcome__c Input__c Output__c Started_At__c Completed_At__c Input_Tokens__c Output_Tokens__c Total_Tokens__c Error_Details__c'
        .split(' ')
    ) {
      if (
        !AI_Step_Run__c.SObjectType.getDescribe()
          .fields.getMap()
          .get(key)
          .getDescribe()
          .isCreateable()
      )
        throw new AIExecutionContext.ExecutionException(
          'Step field creation access required.'
        );
    }
  }
  public static String advance(Id runId) {
    AI_Run__c row = state(runId);
    if (row.Status__c != 'In Progress')
      throw new AIExecutionContext.ExecutionException('Run is not active.');
    AI_Requirement__c accessible = [
      SELECT Id
      FROM AI_Requirement__c
      WHERE Id = :row.Requirement__c
      WITH USER_MODE
    ];
    requireWrite(row);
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
    if (!row.Cancellation_Requested__c)
      r = AIOrchestrationEngine.evaluate(c);
    // No DML or row locks before the handler's possible HTTP call.
    AI_Run__c fresh = lockRun(runId);
    if (
      fresh.Completed_Steps__c != c.sequence ||
      fresh.Current_Node_Key__c != c.currentNode
    )
      throw new AIExecutionContext.ExecutionException('Stale step.');
    Savepoint sp = Database.setSavepoint();
    try {
      AI_Run__c patch = new AI_Run__c(Id = runId, Status__c = 'In Progress');
      if (fresh.Cancellation_Requested__c)
        patch.Status__c = 'Cancelled';
      if (r != null) {
        persistStep(c, n, r, started);
        c.inputTokens += r.inputTokens;
        c.outputTokens += r.outputTokens;
        c.totalTokens += r.totalTokens;
        c.metadata.putAll(r.metadata);
        c.sequence++;
        c.addOutput(c.currentNode, r.output);
        c.currentNode = r.nextNode;
        patch.Completed_Steps__c = c.sequence;
        patch.Input_Tokens__c = c.inputTokens;
        patch.Output_Tokens__c = c.outputTokens;
        patch.Total_Tokens__c = c.totalTokens;
        if (r.error != null)
          patch.Error_Details__c = r.error;
        if (!fresh.Cancellation_Requested__c) {
          if (r.fatal)
            patch.Status__c = 'Failed';
          else if (r.terminal)
            patch.Status__c = r.outcome;
        }
      }
      if (patch.Status__c != 'In Progress') {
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
      return patch.Status__c;
    } catch (Exception e) {
      Database.rollback(sp);
      throw e;
    }
  }
  private static void persistStep(
    AIExecutionContext c,
    AIWorkflowDefinition.Node n,
    AINodeResult r,
    Datetime started
  ) {
    if (r.output.text != null && r.output.text.length() > 32000) {
      r.output.versionId = AIExecutionContext.saveVersion(
        c.runId,
        r.output.text
      );
      r.output.text = null;
    }
    AI_Step_Run__c step = new AI_Step_Run__c(
      Run__c = c.runId,
      Node_Key__c = c.currentNode,
      Node_Type__c = n?.type,
      Agent__c = c.agents.get(n?.agentKey)?.Id,
      Sequence__c = c.sequence + 1,
      Attempt_Number__c = 1,
      Execution_Key__c = c.runId + ':' + String.valueOf(c.sequence + 1) + ':1',
      Status__c = r.status,
      Outcome__c = r.outcome,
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
      Started_At__c = started,
      Completed_At__c = System.now(),
      Input_Tokens__c = r.inputTokens,
      Output_Tokens__c = r.outputTokens,
      Total_Tokens__c = r.totalTokens,
      Error_Details__c = r.error
    );
    writing = true;
    try {
      insert as user step;
    } finally {
      writing = false;
    }
  }
}
