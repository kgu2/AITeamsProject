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
  public class Choice {
    @AuraEnabled
    public String category { get; set; }
    @AuraEnabled
    public String node { get; set; }
    @AuraEnabled
    public String agent { get; set; }
    @AuraEnabled
    public Id stepId { get; set; }
  }
  public class Escalation {
    @AuraEnabled
    public Integer cycle { get; set; }
    @AuraEnabled
    public String source { get; set; }
    @AuraEnabled
    public String category { get; set; }
    @AuraEnabled
    public String reason { get; set; }
    @AuraEnabled
    public String detail { get; set; }
    @AuraEnabled
    public Boolean question { get; set; }
  }
  // Safe projection of the persisted context for the review page.
  public class Evidence {
    public List<Choice> targets;
    public Escalation escalation;
  }
  private class ReviewContext {
    public String summary;
    public List<Id> sourceStepIds;
    public Id targetStepId;
    public String targetAgent;
    public Integer revisionNumber, maxRevisions;
    public List<Choice> targets;
    public Escalation escalation;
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
    if (
      e instanceof AIChangeSet.InvalidException &&
      AIPublicationGate.guidance.containsKey(e.getMessage())
    )
      return new ApprovalException(AIPublicationGate.explain(e.getMessage()));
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
  private static Boolean routing = false;
  private static Id deciding;
  public static Boolean decidingApproval(Id key) {
    return key != null && deciding == key;
  }
  public static Boolean isRouting() {
    return routing;
  }
  private without sharing class DecisionWriter {
    // Only called after the run and approval are locked and assignment rechecked.
    public Boolean managed(AI_Approval__c row) {
      AI_Step_Run__c step = [
        SELECT Node_Type__c
        FROM AI_Step_Run__c
        WHERE Id = :row.Step_Run__c AND Run__c = :row.Run__c
        WITH SYSTEM_MODE
      ];
      return step.Node_Type__c == 'approval';
    }
    private String beginRevision(
      AIExecutionContext c,
      AIWorkflowDefinition.Node node,
      AI_Approval__c row,
      String feedback
    ) {
      Integer cap = AIApprovalNodeHandler.revisionLimit(node);
      if (cap == 0)
        throw new ApprovalException(
          'Changes Requested is unavailable for this approval.'
        );
      List<AIWorkflowDefinition.Node> path = AIApprovalNodeHandler.revisionPath(
        c.workflow,
        node
      );
      AIWorkflowDefinition.Node agent = path[0];
      AIExecutionContext.NodeOutput prior = c.outputs.get(agent.id);
      ReviewContext review = parseContext(row.Context_JSON__c);
      if (
        prior?.stepId == null ||
        prior.outcome != 'success' ||
        prior.stepId != review.targetStepId ||
        c.revision != null ||
        review.revisionNumber != (prior.revisionNumber ?? 0) ||
        review.maxRevisions != cap ||
        review.sourceStepIds == null ||
        !review.sourceStepIds.contains(prior.stepId)
      )
        throw new ApprovalException(
          'The reviewed output no longer matches this gate.'
        );
      if (review.revisionNumber >= cap)
        throw new ApprovalException(
          'Revision limit reached. Approve or reject the current deliverable.'
        );
      if (c.sequence + path.size() + 2 >= c.maxSteps)
        throw new ApprovalException(
          'Insufficient workflow steps for a revision.'
        );
      Set<Id> attempts = new Set<Id>();
      for (AIWorkflowDefinition.Node current : path) {
        AIExecutionContext.NodeOutput saved = c.outputs.get(current.id);
        if (
          saved?.stepId == null ||
          saved.outcome != 'success' ||
          (current.type == 'agent' &&
          !review.sourceStepIds.contains(saved.stepId)) ||
          !attempts.add(saved.stepId)
        )
          throw new ApprovalException(
            'The reviewed agent chain no longer matches this approval.'
          );
      }
      Map<Id, AI_Step_Run__c> completed = new Map<Id, AI_Step_Run__c>(
        [
          SELECT Id, Sequence__c, Node_Key__c
          FROM AI_Step_Run__c
          WHERE
            Id IN :attempts
            AND Run__c = :row.Run__c
            AND Node_Type__c IN ('agent', 'runAutomatedTests')
            AND Status__c = 'Completed'
          WITH SYSTEM_MODE
        ]
      );
      Integer expected = c.sequence - path.size() + 1;
      for (AIWorkflowDefinition.Node current : path) {
        AI_Step_Run__c source = completed.get(c.outputs.get(current.id).stepId);
        if (
          source == null ||
          !current.id.equals(source.Node_Key__c) ||
          source.Sequence__c != expected
        )
          throw new ApprovalException(
            'The revision chain must match the latest completed agent steps.'
          );
        expected++;
      }
      AIExecutionContext.Revision revision = new AIExecutionContext.Revision();
      revision.ordinal = review.revisionNumber + 1;
      revision.gateId = node.id;
      revision.targetId = agent.id;
      revision.approvalId = row.Id;
      revision.feedback = feedback;
      revision.prior = prior;
      // Preserve historical rows and Files. New prompts must not see stale reviews.
      for (AIWorkflowDefinition.Node current : path)
        c.outputs.remove(current.id);
      c.revision = revision;
      return agent.id;
    }
    // The approver may lack edit access, so save on behalf of the run owner.
    private Id attach(AI_Run__c run, String title, String name, String body) {
      ContentVersion file = new ContentVersion(
        OwnerId = run.CreatedById,
        Title = title,
        PathOnClient = name,
        FirstPublishLocationId = run.Id,
        VersionData = Blob.valueOf(body)
      );
      insert as system file;
      return file.Id;
    }
    // The recorded choice makes a repeated request idempotent.
    public String selected(AI_Approval__c row) {
      String output = [
        SELECT Output__c
        FROM AI_Step_Run__c
        WHERE Id = :row.Step_Run__c
        WITH SYSTEM_MODE
      ]
      .Output__c;
      return output == null
        ? null
        : (String) ((Map<String, Object>) ((Map<String, Object>) JSON.deserializeUntyped(
                output
              ))
              .get('result'))
            .get('category');
    }
    public void route(
      AI_Approval__c row,
      String outcome,
      String feedback,
      String category
    ) {
      AI_Run__c run = [
        SELECT
          Id,
          CreatedById,
          Requirement__c,
          Status__c,
          Current_Node_Key__c,
          Active_Execution_Key__c,
          Completed_Steps__c,
          Cancellation_Requested__c,
          Workflow_Snapshot__c,
          Context_JSON__c,
          Total_Tokens__c,
          Max_Tokens__c
        FROM AI_Run__c
        WHERE Id = :row.Run__c
        WITH SYSTEM_MODE
      ];
      AI_Step_Run__c step = [
        SELECT
          Id,
          Node_Key__c,
          Status__c,
          Sequence__c,
          Attempt_Number__c,
          Execution_Key__c
        FROM AI_Step_Run__c
        WHERE Id = :row.Step_Run__c AND Run__c = :run.Id
        WITH SYSTEM_MODE
        FOR UPDATE
      ];
      Boolean revise = outcome == 'Changes Requested';
      Boolean continuing = outcome == 'Approved' || revise;
      Boolean cancel = outcome == 'Cancelled';
      String chosen;
      if (
        run.Status__c != 'Waiting for Approval' ||
        step.Status__c != 'Waiting for Approval' ||
        !('approval:' + row.Id).equals(run.Active_Execution_Key__c) ||
        !step.Node_Key__c.equals(run.Current_Node_Key__c) ||
        step.Sequence__c != run.Completed_Steps__c + 1 ||
        !AIWorkflowDispatcher.key(
            run.Id,
            step.Node_Key__c,
            step.Sequence__c.intValue(),
            step.Attempt_Number__c.intValue()
          )
          .equals(step.Execution_Key__c) ||
        (!cancel && run.Cancellation_Requested__c)
      )
        throw new ApprovalException(
          'Approval no longer matches the waiting execution.'
        );
      Datetime now = System.now();
      AI_Run__c patch = new AI_Run__c(
        Id = run.Id,
        Last_Activity__c = now,
        Current_Node_Key__c = null,
        Status__c = continuing ? 'In Progress' : outcome,
        Active_Execution_Key__c = null,
        Completed_At__c = continuing ? null : now,
        Cancellation_Requested__c = cancel,
        Execution_Deadline__c = continuing ? now.addHours(2) : null,
        Next_Execution_At__c = continuing ? now : null
      );
      if (!cancel) {
        String source = run.Context_JSON__c;
        if (source.startsWith('{"contentVersionId":')) {
          Id version = (Id) ((Map<String, Object>) JSON.deserializeUntyped(
              source
            ))
            .get('contentVersionId');
          source = [
              SELECT VersionData
              FROM ContentVersion
              WHERE Id = :version
              WITH SYSTEM_MODE
            ]
            .VersionData.toString();
        }
        AIExecutionContext c = AIExecutionContext.decode(source);
        c.workflow = AIWorkflowParser.parse(run.Workflow_Snapshot__c);
        AIWorkflowDefinition.Node node = AITransitionService.current(c);
        if (
          node.type != 'approval' ||
          c.runId != run.Id ||
          c.requirement.Id != run.Requirement__c ||
          !node.id.equals(step.Node_Key__c) ||
          c.sequence != run.Completed_Steps__c ||
          c.totalTokens != run.Total_Tokens__c ||
          c.maxTokens != run.Max_Tokens__c ||
          (AIApprovalNodeHandler.configuredUser(node) ?? run.CreatedById) !=
          row.Assigned_To__c
        )
          throw new ApprovalException(
            'Approval does not match the execution snapshot.'
          );
        AINodeResult result = new AINodeResult(outcome.toLowerCase());
        String target;
        Boolean structured = !AIFeedback.targets(node).isEmpty();
        if (category != null && !(revise && structured))
          throw new ApprovalException(
            'Feedback targets are unavailable for this approval.'
          );
        if (revise && structured) {
          Map<String, Id> reviewed = new Map<String, Id>();
          for (Choice item : parseContext(row.Context_JSON__c).targets)
            reviewed.put(item.category, item.stepId);
          AIFeedback.Cycle cycle = AIFeedback.human(
            c,
            node,
            row.Id,
            step.Id,
            category,
            reviewed,
            feedback
          );
          cycle.feedbackHash = AIChangeSet.hash(cycle.packet);
          cycle.feedbackVersion = attach(
            run,
            'Revision feedback ' + cycle.ordinal,
            'feedback.json',
            cycle.packet
          );
          target = cycle.target;
          chosen = cycle.category;
        } else if (revise) {
          target = beginRevision(c, node, row, feedback);
        } else {
          if (continuing)
            AIGitPublication.confirm(row.Id, c);
          if (c.feedback != null) {
            AIFeedback.decided(c, node, step.Id, outcome, feedback);
            result.output.basis = AIFeedback.basis(c, node.id);
          }
          if (continuing)
            target = AITransitionService.resolve(c, node, result);
          result.output.stepId = step.Id;
          c.addOutput(node.id, result.output);
        }
        c.currentNode = target;
        c.sequence++;
        patch.Completed_Steps__c = c.sequence;
        patch.Current_Node_Key__c = target;
        String encoded = c.encode();
        if (encoded.length() > 120000) {
          if (encoded.length() > 500000)
            throw new ApprovalException(
              'Execution context exceeds the size limit.'
            );
          encoded = JSON.serialize(
            new Map<String, Id>{
              'contentVersionId' => attach(
                run,
                AIExecutionContext.STATE_TITLE,
                'run-state.txt',
                encoded
              )
            }
          );
        }
        patch.Context_JSON__c = encoded;
      }
      Map<String, Object> decision = new Map<String, Object>{
        'approvalId' => row.Id,
        'outcome' => outcome
      };
      if (chosen != null) {
        decision.put('category', chosen);
        decision.put('target', patch.Current_Node_Key__c);
      }
      routing = true;
      try {
        update as system new AI_Step_Run__c(
          Id = step.Id,
          Status__c = cancel ? 'Cancelled' : 'Completed',
          Completed_At__c = now,
          Last_Activity__c = now,
          Outcome__c = outcome,
          Output__c = JSON.serialize(
            new Map<String, Object>{ 'result' => decision }
          )
        );
        update as system patch;
        if (!continuing)
          update as system new AI_Requirement__c(
            Id = run.Requirement__c,
            Status__c = outcome
          );
      } finally {
        routing = false;
      }
      // Never run agent work with a different reviewer's credentials.
      if (continuing && run.CreatedById == UserInfo.getUserId())
        AIWorkflowDispatcher.start(run.Id);
    }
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

  public static Boolean sensitive(String value) {
    return AIExecutionContext.containsSecret(value) ||
      (value != null &&
      AIExecutionContext.matchesSensitive(
        value,
        Pattern.compile(
          '(?i)(authorization|cookie|session[_-]?id|refresh[_-]?token|x-api-key)["\\s]*[:=]'
        ),
        true
      ));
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
      ids.isEmpty() ||
      !ContentDocument.SObjectType.getDescribe(SObjectDescribeOptions.DEFERRED)
        .isAccessible()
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
      AI_Step_Run__c linked = [
        SELECT Node_Type__c, Status__c, Attempt_Number__c
        FROM AI_Step_Run__c
        WHERE Id = :req.stepRunId
        WITH USER_MODE
      ];
      if (
        linked.Node_Type__c == 'approval' &&
        (linked.Status__c != 'Waiting for Approval' ||
        linked.Attempt_Number__c != req.attempt)
      )
        throw new ApprovalException('Invalid workflow gate attempt.');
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
      AIApprovalNotification.afterInsert(row.Id);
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
  @TestVisible
  private static Integer pageSize = 25;
  public static AIApprovalPage inbox(
    String status,
    String search,
    Datetime cursorTime,
    Id cursorId
  ) {
    Id actor = UserInfo.getUserId();
    Boolean pending = status == 'Pending';
    if (
      !new Set<String>{
          'Pending',
          'History',
          'Approved',
          'Rejected',
          'Changes Requested',
          'Cancelled'
        }
        .contains(status) || (cursorTime == null) != (cursorId == null)
    )
      throw new ApprovalException('Check approval filters and refresh.');
    AIApprovalPage page = new AIApprovalPage();
    page.pending = [
      SELECT COUNT()
      FROM AI_Approval__c
      WHERE Assigned_To__c = :actor AND Status__c = 'Pending'
      WITH USER_MODE
    ];
    // Resolutions are immutable. Cancellation has no decision timestamp.
    String field = pending ? 'Requested_At__c' : 'LastModifiedDate';
    String dir = pending ? ' ASC' : ' DESC';
    String op = pending ? ' > ' : ' < ';
    String query = 'SELECT Id, Name, Run__c, Run__r.Name, Run__r.Workflow__r.Name, Step_Run__c, Step_Run__r.Name, Step_Run__r.Node_Key__c, Step_Run__r.Sequence__c, Step_Run__r.Attempt_Number__c, Assigned_To__r.Name, Status__c, Requested_At__c, Decision_At__c, LastModifiedDate FROM AI_Approval__c WHERE Assigned_To__c=:actor';
    Map<String, Object> args = new Map<String, Object>{
      'actor' => actor,
      'size' => pageSize + 1
    };
    if (status == 'History')
      query += ' AND Status__c != \'Pending\'';
    else {
      query += ' AND Status__c=:filterStatus';
      args.put('filterStatus', status);
    }
    if (String.isNotBlank(search)) {
      args.put(
        'term',
        '%' +
          search.trim().left(100).replace('%', '\\%').replace('_', '\\_') +
          '%'
      );
      query += ' AND (Name LIKE :term OR Run__r.Name LIKE :term OR Run__r.Workflow__r.Name LIKE :term OR Step_Run__r.Name LIKE :term OR Step_Run__r.Node_Key__c LIKE :term)';
    }
    if (cursorId != null) {
      args.put('stamp', cursorTime);
      args.put('lastId', cursorId);
      query +=
        ' AND (' +
        field +
        op +
        ':stamp OR (' +
        field +
        ' = :stamp AND Id' +
        op +
        ':lastId))';
    }
    query += ' ORDER BY ' + field + dir + ', Id' + dir + ' LIMIT :size';
    page.rows = Database.queryWithBinds(query, args, AccessLevel.USER_MODE);
    page.more = page.rows.size() > pageSize;
    if (page.more)
      page.rows.remove(pageSize);
    return page;
  }
  public static Boolean validateApprover(Id approvalId) {
    return getApproval(approvalId).Assigned_To__c == UserInfo.getUserId();
  }
  public static AI_Approval__c approve(Id approvalId, String comments) {
    return resolve(approvalId, 'Approved', comments);
  }
  // The identity shown on the review screen must still be the saved one.
  public static AI_Approval__c approve(
    Id approvalId,
    String comments,
    String identity
  ) {
    try {
      new DecisionWriter().lockParents(read(approvalId).Run__c, approvalId);
      AIGitPublication.displayed(approvalId, identity);
    } catch (Exception e) {
      throw failure(e);
    }
    return approve(approvalId, comments);
  }
  public static AI_Approval__c reject(Id approvalId, String comments) {
    return resolve(approvalId, 'Rejected', comments);
  }
  public static AI_Approval__c requestChanges(Id approvalId, String comments) {
    return requestChanges(approvalId, comments, null);
  }
  public static AI_Approval__c requestChanges(
    Id approvalId,
    String comments,
    String category
  ) {
    return resolve(
      approvalId,
      'Changes Requested',
      comments,
      String.isBlank(category) ? null : category
    );
  }
  public static void cancelApproval(Id approvalId) {
    resolve(approvalId, 'Cancelled', null);
  }

  private static AI_Approval__c resolve(
    Id approvalId,
    String outcome,
    String comments
  ) {
    return resolve(approvalId, outcome, comments, null);
  }
  private static AI_Approval__c resolve(
    Id approvalId,
    String outcome,
    String comments,
    String category
  ) {
    try {
      Boolean cancel = outcome == 'Cancelled';
      AI_Approval__c initialRow = read(approvalId);
      if (!cancel && initialRow.Assigned_To__c != UserInfo.getUserId())
        throw new ApprovalException('Only the assigned approver may decide.');
      DecisionWriter writer = new DecisionWriter();
      if (cancel)
        AIRunService.requireWrite(readRun(initialRow.Run__c, false));
      writer.lockParents(initialRow.Run__c, approvalId);
      AI_Approval__c row = read(approvalId);
      Boolean gate = writer.managed(row);
      AI_Run__c run;
      if (cancel || !gate)
        run = readRun(initialRow.Run__c, false);
      if (cancel)
        AIRunService.requireWrite(run);
      if (row.Run__c != initialRow.Run__c)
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
            : feedback.equals(row.Comments__c)) ||
          (category != null && !category.equals(writer.selected(row)))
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
        if (!gate)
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
      Savepoint beforeDecision = Database.setSavepoint();
      try {
        deciding = row.Id;
        try {
          if (gate && outcome == 'Approved')
            AIGitPublication.seal(row.Id);
          writer.finish(row.Id, outcome, feedback, patch.Decision_At__c);
        } finally {
          deciding = null;
        }
        if (gate)
          writer.route(row, outcome, feedback, category);
        else if (category != null)
          throw new ApprovalException(
            'Feedback targets are unavailable for this approval.'
          );
      } catch (Exception e) {
        Database.rollback(beforeDecision);
        throw e;
      } finally {
        Database.releaseSavepoint(beforeDecision);
      }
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
