public with sharing class AIWorkflowService {
  public class WorkflowException extends Exception {
  }
  private static Map<Id, String> authorized = new Map<Id, String>();
  private static void manage() {
    if (!FeatureManagement.checkPermission('Manage_AI_Workflows'))
      throw new WorkflowException('Manage AI Workflows permission required.');
  }
  public static AI_Workflow__c details(Id workflowId) {
    List<AI_Workflow__c> rows = [
      SELECT
        Id,
        Name,
        Description__c,
        Workflow_Key__c,
        Developer_Key__c,
        Version__c,
        Status__c,
        Is_Active__c,
        Published_Date__c,
        Definition_JSON__c,
        Max_Steps__c,
        Max_Retries__c
      FROM AI_Workflow__c
      WHERE Id = :workflowId
      WITH USER_MODE
    ];
    if (rows.isEmpty())
      throw new WorkflowException('Workflow unavailable.');
    return rows[0];
  }
  public static AIWorkflowDefinition getDefinition(Id workflowId) {
    return AIWorkflowParser.parse(details(workflowId).Definition_JSON__c);
  }
  public static AI_Workflow__c latestActive(String family) {
    List<AI_Workflow__c> rows = [
      SELECT Id
      FROM AI_Workflow__c
      WHERE
        Workflow_Key__c = :family
        AND Status__c = 'Published'
        AND Is_Active__c = TRUE
      WITH USER_MODE
      LIMIT 1
    ];
    return rows.isEmpty() ? null : details(rows[0].Id);
  }
  public static AIWorkflowValidator.Result validateDraft(Id workflowId) {
    AI_Workflow__c w = details(workflowId);
    if (w.Status__c != 'Draft')
      throw new WorkflowException('Select a draft workflow.');
    return AIWorkflowValidator.validate(w);
  }
  private static List<AI_Workflow__c> lockFamily(AI_Workflow__c w) {
    return [
      SELECT Id, Workflow_Key__c, Version__c, Status__c, Is_Active__c
      FROM AI_Workflow__c
      WHERE Workflow_Key__c = :w.Workflow_Key__c
      WITH USER_MODE
      FOR UPDATE
    ];
  }
  private static void change(Id workflowId, String operation) {
    AI_Workflow__c patch = new AI_Workflow__c(
      Id = workflowId,
      Is_Active__c = operation == 'Publish'
    );
    if (operation == 'Publish') {
      patch.Status__c = 'Published';
      patch.Published_Date__c = System.now();
    }
    if (operation == 'Archive')
      patch.Status__c = 'Archived';
    authorized.put(workflowId, operation);
    try {
      update as user patch;
    } finally {
      authorized.remove(workflowId);
    }
  }
  public static AIWorkflowValidator.Result publish(Id workflowId) {
    manage();
    AI_Workflow__c initial = details(workflowId);
    List<AI_Workflow__c> family = lockFamily(initial);
    AI_Workflow__c w = details(workflowId);
    if (w.Workflow_Key__c != initial.Workflow_Key__c)
      throw new WorkflowException('Workflow changed. Retry.');
    AIWorkflowValidator.Result result = validateDraft(workflowId);
    if (!result.isValid)
      return result;
    Savepoint sp = Database.setSavepoint();
    try {
      for (AI_Workflow__c other : family)
        if (other.Is_Active__c)
          change(other.Id, 'Deactivate');
      change(workflowId, 'Publish');
    } catch (Exception e) {
      Database.rollback(sp);
      throw new WorkflowException(
        'Publication failed. Check permissions and concurrent family changes.'
      );
    }
    return result;
  }
  public static Id cloneDraft(Id workflowId) {
    manage();
    AI_Workflow__c original = details(workflowId);
    Decimal highest = 0;
    for (AI_Workflow__c member : lockFamily(original))
      highest = Math.max(highest, member.Version__c);
    if (highest >= 999999)
      throw new WorkflowException('Version range exhausted.');
    AI_Workflow__c draft = original.clone(false);
    draft.Version__c = highest + 1;
    draft.Developer_Key__c = versionKey(draft);
    draft.Status__c = 'Draft';
    draft.Is_Active__c = false;
    draft.Published_Date__c = null;
    insert as user draft;
    return draft.Id;
  }
  public static void archive(Id workflowId) {
    manage();
    AI_Workflow__c w = details(workflowId);
    lockFamily(w);
    if (details(workflowId).Status__c != 'Published')
      throw new WorkflowException('Select a published workflow.');
    change(workflowId, 'Archive');
  }
  private static String versionKey(AI_Workflow__c w) {
    return w.Workflow_Key__c + '_V' + w.Version__c.intValue();
  }
  // Called before DML for all entry points. Only one lifecycle update may consume a grant.
  public static void guard(
    List<AI_Workflow__c> rows,
    Map<Id, AI_Workflow__c> previous
  ) {
    for (AI_Workflow__c w : rows) {
      AI_Workflow__c prior = previous == null ? null : previous.get(w.Id);
      String op = authorized.remove(w.Id);
      if (
        String.isBlank(w.Workflow_Key__c) ||
        !Pattern.matches('[A-Za-z0-9_]+', w.Workflow_Key__c) ||
        w.Version__c == null ||
        w.Version__c < 1 ||
        !versionKey(w).equalsIgnoreCase(w.Developer_Key__c)
      ) {
        w.addError(
          'Specify an alphanumeric family key (underscores allowed) and developer key FAMILY_V1 matching the positive version.'
        );
        continue;
      }
      if (prior != null && prior.Status__c != 'Draft' && op == null) {
        w.addError(
          'Published and archived workflows are immutable. Clone a draft.'
        );
        continue;
      }
      if (op == null) {
        if (
          w.Status__c != 'Draft' ||
          w.Is_Active__c ||
          w.Published_Date__c != null
        )
          w.addError('Use the workflow service to publish or archive.');
      } else {
        if (!sameDefinition(w, prior))
          w.addError('Definition changed during publication.');
        if (op == 'Publish') {
          if (
            prior.Status__c != 'Draft' ||
            w.Status__c != 'Published' ||
            !w.Is_Active__c ||
            w.Published_Date__c == null
          )
            w.addError('Invalid publication.');
        } else if (
          prior.Status__c != 'Published' ||
          w.Is_Active__c ||
          w.Status__c != (op == 'Archive' ? 'Archived' : 'Published') ||
          w.Published_Date__c != prior.Published_Date__c
        )
          w.addError('Invalid lifecycle update.');
      }
      w.Active_Family__c = w.Is_Active__c ? w.Workflow_Key__c : null;
    }
  }
  private static Boolean sameDefinition(AI_Workflow__c a, AI_Workflow__c b) {
    return a.Workflow_Key__c.equals(b.Workflow_Key__c) &&
      a.Developer_Key__c.equals(b.Developer_Key__c) &&
      a.Version__c == b.Version__c &&
      a.Max_Steps__c == b.Max_Steps__c &&
      a.Max_Retries__c == b.Max_Retries__c &&
      a.Definition_JSON__c != null &&
      a.Definition_JSON__c.equals(b.Definition_JSON__c);
  }
}
