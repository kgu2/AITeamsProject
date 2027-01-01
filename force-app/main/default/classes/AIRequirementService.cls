public with sharing class AIRequirementService {
  public class InvalidRequestException extends Exception {
  }
  public static List<AI_Requirement__c> search(
    String term,
    String status,
    String priority
  ) {
    String pattern = '%' + (term ?? '') + '%';
    String query = 'SELECT Id, Name, Status__c, Priority__c, Workflow__r.Name, Submitted_By__r.Name, CreatedDate, (SELECT Status__c FROM AI_Runs__r ORDER BY CreatedDate DESC, Id DESC LIMIT 1) FROM AI_Requirement__c WHERE Name LIKE :pattern';
    if (String.isNotBlank(status))
      query += ' AND Status__c = :status';
    if (String.isNotBlank(priority))
      query += ' AND Priority__c = :priority';
    return Database.queryWithBinds(
      query + ' ORDER BY CreatedDate DESC, Id DESC LIMIT 50',
      new Map<String, Object>{
        'pattern' => pattern,
        'priority' => priority,
        'status' => status
      },
      AccessLevel.USER_MODE
    );
  }
  private static AI_Requirement__c readRow(Id recordId, Boolean lockRow) {
    String query =
      'SELECT Id, Name, Description__c, Acceptance_Criteria__c, Additional_Context__c, Priority__c, Project__c, Workflow__c, Workflow__r.Name, Status__c, Submitted_By__r.Name, Submitted_Date__c, LastModifiedDate FROM AI_Requirement__c WHERE Id = :recordId' +
      (lockRow ? ' FOR UPDATE' : '');
    List<AI_Requirement__c> rows = Database.queryWithBinds(
      query,
      new Map<String, Object>{ 'recordId' => recordId },
      AccessLevel.USER_MODE
    );
    if (rows.isEmpty())
      throw new InvalidRequestException('Requirement unavailable.');
    return rows[0];
  }
  private static String revision(AI_Requirement__c q) {
    return EncodingUtil.convertToHex(
      Crypto.generateDigest(
        'SHA-256',
        Blob.valueOf(
          JSON.serialize(
            new List<Object>{
              q.Id,
              q.LastModifiedDate,
              q.Status__c,
              q.Name,
              q.Description__c,
              q.Acceptance_Criteria__c,
              q.Additional_Context__c,
              q.Priority__c,
              q.Project__c,
              q.Workflow__c
            }
          )
        )
      )
    );
  }
  public static Map<String, Object> detail(Id recordId) {
    AI_Requirement__c q = readRow(recordId, false);
    return new Map<String, Object>{ 'record' => q, 'revision' => revision(q) };
  }
  private static void validate(AI_Requirement__c q) {
    if (String.isBlank(q.Name) || String.isBlank(q.Description__c))
      throw new InvalidRequestException(
        'Enter a name and business requirement.'
      );
  }
  public static Map<String, Object> saveDraft(
    AI_Requirement__c draft,
    String expected
  ) {
    validate(draft);
    AI_Requirement__c patch = new AI_Requirement__c(
      Id = draft.Id,
      Name = draft.Name.trim(),
      Description__c = draft.Description__c,
      Acceptance_Criteria__c = draft.Acceptance_Criteria__c,
      Additional_Context__c = draft.Additional_Context__c,
      Priority__c = draft.Priority__c ?? 'Medium',
      Project__c = draft.Project__c,
      Workflow__c = draft.Workflow__c
    );
    if (patch.Id == null) {
      patch.Status__c = 'Draft';
      insert as user patch;
    } else {
      AI_Requirement__c current = readRow(patch.Id, true);
      if (current.Status__c != 'Draft' || revision(current) != expected)
        throw new InvalidRequestException(
          'Draft changed. Refresh before editing.'
        );
      update as user patch;
    }
    return detail(patch.Id);
  }
  public static List<AI_Run__c> history(Id recordId) {
    readRow(recordId, false);
    List<AI_Run__c> runs = [
      SELECT
        Id,
        Name,
        Workflow__r.Developer_Key__c,
        Status__c,
        Started_At__c,
        Completed_At__c,
        Total_Tokens__c,
        Error_Details__c
      FROM AI_Run__c
      WHERE Requirement__c = :recordId
      WITH USER_MODE
      ORDER BY CreatedDate DESC, Id DESC
      LIMIT 25
    ];
    for (AI_Run__c r : runs)
      if (r.Error_Details__c != null)
        r.Error_Details__c = AIExecutionContext.containsSecret(
            r.Error_Details__c
          )
          ? 'Execution error. Review the run securely.'
          : r.Error_Details__c.left(240);
    return runs;
  }
  public static Map<String, Id> launch(
    Id recordId,
    String expected,
    Id priorRun
  ) {
    Savepoint sp = Database.setSavepoint();
    try {
      AI_Requirement__c q = readRow(recordId, true);
      validate(q);
      if (revision(q) != expected || q.Workflow__c == null)
        throw new InvalidRequestException(
          'Select a published workflow and refresh stale records.'
        );
      if (priorRun == null) {
        if (q.Status__c != 'Draft')
          throw new InvalidRequestException('Only drafts can be submitted.');
      } else {
        List<AI_Run__c> latest = [
          SELECT Id, Status__c
          FROM AI_Run__c
          WHERE Requirement__c = :recordId
          WITH USER_MODE
          ORDER BY CreatedDate DESC, Id DESC
          LIMIT 1
        ];
        if (
          !new Set<String>{ 'Failed', 'Cancelled' }.contains(q.Status__c) ||
          latest.isEmpty() ||
          latest[0].Id != priorRun ||
          latest[0].Status__c != q.Status__c
        )
          throw new InvalidRequestException(
            'Refresh and retry only the latest failed or cancelled run.'
          );
      }
      Id runId = AIRunService.initialize(recordId);
      AIWorkflowDispatcher.start(runId);
      if (AIRunService.state(runId).Active_Execution_Key__c == null)
        throw new InvalidRequestException(
          'Dispatch unavailable. Try again later.'
        );
      return new Map<String, Id>{
        'requirementId' => recordId,
        'runId' => runId
      };
    } catch (Exception e) {
      Database.rollback(sp);
      if (e instanceof InvalidRequestException)
        throw e;
      // Only relay fixed project validation messages, never raw DML or callout diagnostics.
      if (e instanceof AIExecutionContext.ExecutionException) {
        if (e.getMessage() == AIUsageBudget.SPENT)
          throw new InvalidRequestException(AIUsageBudget.SPENT);
        if (
          e.getMessage() ==
          'Select an AI Project for agents with repository tools.'
        )
          throw new InvalidRequestException(
            'Select an AI Project before submitting this workflow. Its agents use repository tools.'
          );
        if (
          e.getMessage() ==
          'Verify GitHub on an accessible AI Project before launch.'
        )
          throw new InvalidRequestException(
            'Check your AI Project access and run Test Connection on the project before submitting.'
          );
      }
      throw new InvalidRequestException(
        'Could not start execution. Check workflow availability, permissions and active runs.'
      );
    } finally {
      Database.releaseSavepoint(sp);
    }
  }
  public static List<AI_Workflow__c> catalog() {
    return [
      SELECT Id, Name, Version__c
      FROM AI_Workflow__c
      WHERE Is_Active__c = TRUE AND Status__c = 'Published'
      WITH USER_MODE
      ORDER BY Name
      LIMIT 500
    ];
  }
  public static Map<String, Object> preview(Id workflowId) {
    AI_Workflow__c w = [
      SELECT Description__c, Definition_JSON__c, Max_Steps__c, Max_Retries__c
      FROM AI_Workflow__c
      WHERE Id = :workflowId AND Is_Active__c = TRUE AND Status__c = 'Published'
      WITH USER_MODE
    ];
    if (AIExecutionContext.containsSecret(JSON.serialize(w)))
      throw new InvalidRequestException('Workflow preview unavailable.');
    AIWorkflowDefinition def = AIWorkflowParser.parse(w.Definition_JSON__c);
    List<String> lines = new List<String>();
    Set<String> keys = new Set<String>();
    for (AIWorkflowDefinition.Node n : def.nodes) {
      if (n.type == 'agent')
        keys.add(n.agentKey);
      List<String> routes = new List<String>();
      for (String key : n.transitions.keySet())
        routes.add(key + ' → ' + n.transitions.get(key));
      lines.add(
        n.id +
          ' · ' +
          (n.label ?? n.type) +
          ' · ' +
          (n.agentKey ?? n.outcome ?? n.type) +
          ' ' +
          String.join(routes, ', ')
      );
    }
    Boolean requiresProject = false;
    if (!keys.isEmpty()) {
      for (AI_Agent__c agent : [
        SELECT Tool_Configuration__c
        FROM AI_Agent__c
        WHERE Agent_Key__c IN :keys AND Is_Active__c = TRUE
        WITH USER_MODE
      ]) {
        if (!AIToolRegistry.parse(agent.Tool_Configuration__c).isEmpty()) {
          requiresProject = true;
          break;
        }
      }
    }
    return new Map<String, Object>{
      'requiresProject' => requiresProject,
      'description' => w.Description__c,
      'steps' => w.Max_Steps__c,
      'retries' => w.Max_Retries__c,
      'tokens' => AIOrchestrationEngine.tokenLimit(def.getNode(def.startNode)),
      'lines' => lines
    };
  }
}
