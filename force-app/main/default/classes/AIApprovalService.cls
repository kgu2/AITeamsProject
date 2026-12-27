public with sharing class AIApprovalService {
  public class ApprovalException extends Exception {
  }
  public class Request {
    public Id runId;
    public Id stepRunId;
    public Id approverId;
    public Integer attempt;
    public String instructions;
    public String contextJson;
    public List<Id> artifactIds;
  }
  private class ReviewContext {
    public String summary;
    public List<Id> artifactIds;
  }
  private static final String MISSING = 'Approval not found or inaccessible.';
  private static final String BUSY = 'Record locked. Retry the operation.';
  private static final String CONFLICT = 'Conflicting request for this approval attempt.';
  private static final String INVALID = 'Invalid review context or artifact references.';
  private static final String FIELDS = 'SELECT Id, Run__c, Step_Run__c, Assigned_To__c, Status__c, Instructions__c, Context_JSON__c, Requested_At__c, Decision_By__c, Decision_At__c, Comments__c FROM AI_Approval__c ';

  private static ApprovalException failure(Exception e) {
    if (e instanceof ApprovalException)
      return (ApprovalException) e;
    String msg = e.getMessage().toLowerCase();
    if (
      msg.contains('lock') ||
      msg.contains('exclusive access') ||
      msg.contains('currently unavailable')
    )
      return new ApprovalException(BUSY);
    return new ApprovalException(
      'Approval operation unavailable. Check record and field access.'
    );
  }

  // Read-only reviewers cannot take edit locks in user mode. Only lock IDs
  // already checked in user mode, then re-read all decision inputs as the caller.
  private without sharing class DecisionWriter {
    public void lockParents(Id runId, Id approvalId) {
      List<AI_Run__c> runs = [
        SELECT Id
        FROM AI_Run__c
        WHERE Id = :runId
        WITH SYSTEM_MODE
        FOR UPDATE
      ];
      if (runs.isEmpty())
        throw new ApprovalException('Invalid or inaccessible workflow run.');
      List<AI_Approval__c> approvals = [
        SELECT Id
        FROM AI_Approval__c
        WHERE Id = :approvalId AND Run__c = :runId
        WITH SYSTEM_MODE
        FOR UPDATE
      ];
      if (approvals.isEmpty())
        throw new ApprovalException(MISSING);
    }
    public void finish(
      Id approvalId,
      String outcome,
      String feedback,
      Datetime decidedAt
    ) {
      AI_Approval__c change = new AI_Approval__c(
        Id = approvalId,
        Status__c = outcome
      );
      if (outcome != 'Cancelled') {
        change.Decision_By__c = UserInfo.getUserId();
        change.Decision_At__c = decidedAt;
        change.Comments__c = feedback;
      }
      update as system change;
    }
  }
  private static AI_Run__c readRun(Id runId, Boolean internal) {
    if (internal) {
      List<AI_Run__c> locked = [
        SELECT Id
        FROM AI_Run__c
        WHERE Id = :runId
        WITH USER_MODE
        FOR UPDATE
      ];
    }
    List<AI_Run__c> runs = [
      SELECT
        Id,
        Status__c,
        Requirement__c,
        Cancellation_Requested__c,
        Execution_Deadline__c
      FROM AI_Run__c
      WHERE Id = :runId
      WITH USER_MODE
    ];
    if (runs.isEmpty())
      throw new ApprovalException('Invalid or inaccessible workflow run.');
    if (internal)
      AIRunService.requireWrite(runs[0]);
    return runs[0];
  }
  private static void eligible(AI_Run__c run, Id stepId) {
    if (
      run.Status__c != 'In Progress' ||
      run.Cancellation_Requested__c ||
      (run.Execution_Deadline__c != null &&
      run.Execution_Deadline__c <= System.now())
    )
      throw new ApprovalException('Workflow no longer eligible for approval.');
    if (
      [
        SELECT COUNT()
        FROM AI_Step_Run__c
        WHERE Id = :stepId AND Run__c = :run.Id
        WITH USER_MODE
      ] != 1
    )
      throw new ApprovalException('Invalid or inaccessible step for this run.');
  }

  private static Boolean sensitive(String value) {
    return AIExecutionContext.containsSecret(value) ||
      (value != null &&
      Pattern.compile(
          '(?i)(authorization|cookie|session[_-]?id|refresh[_-]?token|x-api-key)["\\s]*[:=]'
        )
        .matcher(value)
        .find());
  }
  private static ReviewContext parseContext(String raw) {
    if (String.isBlank(raw))
      return new ReviewContext();
    if (raw.length() > 8192)
      throw new ApprovalException(INVALID);
    ReviewContext ctx = (ReviewContext) JSON.deserializeStrict(
      raw,
      ReviewContext.class
    );
    if (ctx == null || sensitive(ctx.summary))
      throw new ApprovalException(INVALID);
    if (ctx.artifactIds == null)
      ctx.artifactIds = new List<Id>();
    if (ctx.artifactIds.size() > 20)
      throw new ApprovalException(INVALID);
    for (Id doc : ctx.artifactIds)
      if (doc == null || doc.getSObjectType() != ContentDocument.SObjectType)
        throw new ApprovalException(INVALID);
    return ctx;
  }
  private static Set<Id> visibleFiles(Set<Id> ids) {
    if (
      ids.isEmpty() || !ContentDocument.SObjectType.getDescribe().isAccessible()
    )
      return new Set<Id>();
    return new Map<Id, ContentDocument>(
        [SELECT Id FROM ContentDocument WHERE Id IN :ids WITH USER_MODE]
      )
      .keySet();
  }
  private static String contextFor(Request req) {
    try {
      ReviewContext ctx = parseContext(req.contextJson);
      Set<Id> docs = new Set<Id>();
      if (ctx.artifactIds != null)
        docs.addAll(ctx.artifactIds);
      if (req.artifactIds != null)
        docs.addAll(req.artifactIds);
      if (docs.size() > 20 || docs.contains(null))
        throw new ApprovalException(INVALID);
      for (Id doc : docs)
        if (doc.getSObjectType() != ContentDocument.SObjectType)
          throw new ApprovalException(INVALID);
      if (visibleFiles(docs).size() != docs.size())
        throw new ApprovalException(INVALID);
      ctx.artifactIds = new List<Id>(docs);
      ctx.artifactIds.sort();
      String encoded = JSON.serialize(ctx);
      if (encoded.length() > 8192)
        throw new ApprovalException(INVALID);
      return encoded;
    } catch (Exception e) {
      throw new ApprovalException(INVALID);
    }
  }

  // Look up only the technical key in system mode. All payload reads use caller access.
  private static Id replay(String attemptKey, AI_Approval__c wanted) {
    List<AI_Approval__c> matches = [
      SELECT Id
      FROM AI_Approval__c
      WHERE Idempotency_Key__c = :attemptKey
      WITH SYSTEM_MODE
    ];
    if (matches.isEmpty())
      return null;
    AI_Approval__c row = read(matches[0].Id);
    if (
      row.Run__c != wanted.Run__c ||
      row.Step_Run__c != wanted.Step_Run__c ||
      row.Assigned_To__c != wanted.Assigned_To__c ||
      !wanted.Instructions__c.equals(row.Instructions__c) ||
      !wanted.Context_JSON__c.equals(row.Context_JSON__c)
    )
      throw new ApprovalException(CONFLICT);
    return row.Id;
  }

  // Internal orchestration entry point. One step identifies one gate.
  public static Id createApproval(Request req) {
    Savepoint checkpoint;
    try {
      if (
        req == null ||
        req.runId == null ||
        req.stepRunId == null ||
        req.attempt == null ||
        req.attempt < 1 ||
        String.isBlank(req.instructions) ||
        req.instructions.length() > 8192 ||
        sensitive(req.instructions)
      )
        throw new ApprovalException(
          'Provide run, step, positive attempt and safe review instructions.'
        );
      AI_Run__c run = readRun(req.runId, true);
      eligible(run, req.stepRunId);
      if (
        req.approverId == null ||
        [
          SELECT COUNT()
          FROM User
          WHERE Id = :req.approverId AND IsActive = TRUE
          WITH USER_MODE
        ] != 1
      )
        throw new ApprovalException('Select an active approver.');
      String attemptKey =
        String.valueOf(run.Id) +
        ':' +
        req.stepRunId +
        ':' +
        req.attempt;
      AI_Approval__c row = new AI_Approval__c(
        Run__c = run.Id,
        Step_Run__c = req.stepRunId,
        Assigned_To__c = req.approverId,
        Status__c = 'Pending',
        Requested_At__c = System.now(),
        Instructions__c = req.instructions.trim(),
        Context_JSON__c = contextFor(req),
        Idempotency_Key__c = attemptKey
      );
      Id existing = replay(attemptKey, row);
      if (existing != null)
        return existing;
      checkpoint = Database.setSavepoint();
      Database.SaveResult saved = Database.insert(
        row,
        false,
        AccessLevel.SYSTEM_MODE
      );
      if (!saved.isSuccess()) {
        StatusCode code = saved.getErrors()[0].getStatusCode();
        if (code == StatusCode.UNABLE_TO_LOCK_ROW)
          throw new ApprovalException(BUSY);
        if (code != StatusCode.DUPLICATE_VALUE)
          throw new ApprovalException('Could not create approval.');
        existing = replay(attemptKey, row);
        if (existing == null)
          throw new ApprovalException(CONFLICT);
        return existing;
      }
      if (req.approverId != UserInfo.getUserId()) {
        insert as system new AI_Approval__Share(
          ParentId = row.Id,
          UserOrGroupId = req.approverId,
          AccessLevel = 'Read',
          RowCause = Schema.AI_Approval__Share.RowCause.Manual
        );
      }
      read(row.Id);
      return row.Id;
    } catch (Exception e) {
      if (checkpoint != null)
        Database.rollback(checkpoint);
      throw failure(e);
    } finally {
      if (checkpoint != null)
        Database.releaseSavepoint(checkpoint);
    }
  }

  private static AI_Approval__c read(Id approvalId) {
    List<AI_Approval__c> rows = Database.queryWithBinds(
      FIELDS + 'WHERE Id = :approvalId',
      new Map<String, Object>{ 'approvalId' => approvalId },
      AccessLevel.USER_MODE
    );
    if (rows.isEmpty())
      throw new ApprovalException(MISSING);
    return rows[0];
  }
  private static void prepare(List<AI_Approval__c> rows) {
    Map<Id, ReviewContext> contexts = new Map<Id, ReviewContext>();
    Set<Id> docs = new Set<Id>();
    for (AI_Approval__c row : rows) {
      if (sensitive(row.Instructions__c))
        row.Instructions__c = null;
      if (sensitive(row.Comments__c))
        row.Comments__c = null;
      try {
        ReviewContext ctx = parseContext(row.Context_JSON__c);
        if (ctx.artifactIds != null)
          docs.addAll(ctx.artifactIds);
        contexts.put(row.Id, ctx);
      } catch (Exception ignored) {
        row.Context_JSON__c = null;
      }
    }
    Set<Id> visible = visibleFiles(docs);
    for (AI_Approval__c row : rows) {
      ReviewContext ctx = contexts.get(row.Id);
      if (ctx == null)
        continue;
      List<Id> filtered = new List<Id>();
      if (ctx.artifactIds != null)
        for (Id doc : ctx.artifactIds)
          if (visible.contains(doc))
            filtered.add(doc);
      ctx.artifactIds = filtered;
      row.Context_JSON__c = JSON.serialize(ctx);
    }
  }
  public static AI_Approval__c getApproval(Id approvalId) {
    try {
      AI_Approval__c row = read(approvalId);
      prepare(new List<AI_Approval__c>{ row });
      return row;
    } catch (Exception e) {
      throw failure(e);
    }
  }
  public static List<AI_Approval__c> getPendingApprovals() {
    try {
      List<AI_Approval__c> rows = Database.queryWithBinds(
        FIELDS +
        'WHERE Assigned_To__c = :actor AND Status__c = \'Pending\' ORDER BY Requested_At__c, Id LIMIT 50',
        new Map<String, Object>{ 'actor' => UserInfo.getUserId() },
        AccessLevel.USER_MODE
      );
      prepare(rows);
      return rows;
    } catch (Exception e) {
      throw failure(e);
    }
  }
  public static Boolean validateApprover(Id approvalId) {
    return getApproval(approvalId).Assigned_To__c == UserInfo.getUserId();
  }
  public static AI_Approval__c approve(Id approvalId, String comments) {
    return resolve(approvalId, 'Approved', comments);
  }
  public static AI_Approval__c reject(Id approvalId, String comments) {
    return resolve(approvalId, 'Rejected', comments);
  }
  public static AI_Approval__c requestChanges(Id approvalId, String comments) {
    return resolve(approvalId, 'Changes Requested', comments);
  }
  public static void cancelApproval(Id approvalId) {
    resolve(approvalId, 'Cancelled', null);
  }

  private static AI_Approval__c resolve(
    Id approvalId,
    String outcome,
    String comments
  ) {
    try {
      Boolean cancel = outcome == 'Cancelled';
      AI_Approval__c initialRow = read(approvalId);
      if (!cancel && initialRow.Assigned_To__c != UserInfo.getUserId())
        throw new ApprovalException('Only the assigned approver may decide.');
      DecisionWriter writer = new DecisionWriter();
      AI_Run__c run = readRun(initialRow.Run__c, false);
      if (cancel)
        AIRunService.requireWrite(run);
      writer.lockParents(run.Id, approvalId);
      run = readRun(initialRow.Run__c, false);
      if (cancel)
        AIRunService.requireWrite(run);
      AI_Approval__c row = read(approvalId);
      if (row.Run__c != run.Id)
        throw new ApprovalException(MISSING);
      if (!cancel && row.Assigned_To__c != UserInfo.getUserId())
        throw new ApprovalException('Only the assigned approver may decide.');
      String feedback = String.isBlank(comments) ? null : comments.trim();
      if (row.Status__c != 'Pending') {
        if (cancel)
          return null;
        if (
          row.Status__c != outcome ||
          row.Decision_By__c != UserInfo.getUserId() ||
          !(feedback == null
            ? row.Comments__c == null
            : feedback.equals(row.Comments__c))
        )
          throw new ApprovalException('Approval already resolved.');
        prepare(new List<AI_Approval__c>{ row });
        return row;
      }
      AI_Approval__c patch = new AI_Approval__c(
        Id = row.Id,
        Status__c = outcome
      );
      if (!cancel) {
        eligible(run, row.Step_Run__c);
        if (outcome != 'Approved' && feedback == null)
          throw new ApprovalException(
            'Comments are required for this decision.'
          );
        if (
          sensitive(feedback) || (feedback != null && feedback.length() > 32768)
        )
          throw new ApprovalException(
            'Remove sensitive or oversized feedback.'
          );
        patch.Comments__c = feedback;
        patch.Decision_By__c = UserInfo.getUserId();
        patch.Decision_At__c = System.now();
        prepare(new List<AI_Approval__c>{ row });
      }
      writer.finish(row.Id, outcome, feedback, patch.Decision_At__c);
      row.Status__c = outcome;
      row.Comments__c = patch.Comments__c;
      row.Decision_By__c = patch.Decision_By__c;
      row.Decision_At__c = patch.Decision_At__c;
      return row;
    } catch (Exception e) {
      throw failure(e);
    }
  }
}
