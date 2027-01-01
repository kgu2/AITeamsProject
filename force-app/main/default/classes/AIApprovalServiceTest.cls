@IsTest
private class AIApprovalServiceTest {
  private static User reviewer(Boolean active) {
    String tag = active ? 'gateyes' : 'gateno';
    return new User(
      Alias = tag,
      LastName = tag,
      Email = tag + '@example.invalid',
      Username = tag +
        UserInfo.getOrganizationId() +
        System.now().getTime() +
        '@example.invalid',
      ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1]
      .Id,
      TimeZoneSidKey = 'America/New_York',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US',
      IsActive = active
    );
  }
  @TestSetup
  static void setup() {
    AIWorkflowTest.grant();
    User other = reviewer(true);
    insert as system other;
    insert as system reviewer(false);
    insert as system new PermissionSetAssignment(
      AssigneeId = other.Id,
      PermissionSetId = [
        SELECT Id
        FROM PermissionSet
        WHERE Name = 'AgentOps_Access'
      ]
      .Id
    );
    System.runAs(new User(Id = UserInfo.getUserId())) {
      AI_Workflow__c w = AIWorkflowTest.draft();
      w.Definition_JSON__c = '{"schemaVersion":1,"startNode":"begin","nodes":[{"id":"begin","type":"start","transitions":{"success":"done"}},{"id":"done","type":"end","outcome":"Completed"}]}';
      insert w;
      Assert.isTrue(AIWorkflowService.publish(w.Id).isValid);
      for (String name : new List<String>{ 'First', 'Second' }) {
        AI_Requirement__c q = new AI_Requirement__c(
          Name = name,
          Description__c = 'Synthetic',
          Workflow__c = w.Id
        );
        insert q;
        Id runId = AIRunService.initialize(q.Id);
        Assert.areEqual('In Progress', AIOrchestrationEngine.processOne(runId));
      }
    }
  }
  private static AIApprovalService.Request request() {
    AI_Step_Run__c step = [
      SELECT Id, Run__c
      FROM AI_Step_Run__c
      WHERE Run__r.Requirement__r.Name = 'First'
      LIMIT 1
    ];
    AIApprovalService.Request req = new AIApprovalService.Request();
    req.runId = step.Run__c;
    req.stepRunId = step.Id;
    req.attempt = 1;
    req.approverId = UserInfo.getUserId();
    req.instructions = 'Review scope';
    req.contextJson = '{"summary":"Synthetic"}';
    return req;
  }
  private static void invalid(AIApprovalService.Request req, String expected) {
    try {
      AIApprovalService.createApproval(req);
      Assert.fail('Expected invalid request');
    } catch (AIApprovalService.ApprovalException e) {
      Assert.isTrue(e.getMessage().contains(expected), e.getMessage());
    }
  }
  private static void blocked(Id approvalId, String expected) {
    try {
      AIApprovalService.approve(approvalId, null);
      Assert.fail('Expected decision refusal');
    } catch (AIApprovalService.ApprovalException e) {
      Assert.isTrue(e.getMessage().contains(expected), e.getMessage());
    }
  }
  @IsTest
  static void inboxPages() {
    AIApprovalService.Request req = request();
    Id one = AIApprovalService.createApproval(req);
    Assert.areEqual(one, AIApprovalService.createApproval(req));
    Assert.areEqual(1, AIApprovalNotification.scheduled.size());
    Assert.areEqual(one, AIApprovalNotification.scheduled[0]);
    req.attempt++;
    AIApprovalNotification.simulateFailure = true;
    Id two = AIApprovalService.createApproval(req);
    Assert.areEqual(1, AIApprovalNotification.failures);
    AIApprovalService.pageSize = 1;
    AIApprovalPage page = AIApprovalController.inbox('Pending', '', null, null);
    Assert.areEqual(2, page.pending);
    Assert.isTrue(page.more);
    AI_Approval__c top = page.rows[0];
    AIApprovalPage next = AIApprovalController.inbox(
      'Pending',
      null,
      top.Requested_At__c,
      top.Id
    );
    Assert.isFalse(next.more);
    Assert.areEqual(
      new Set<Id>{ one, two },
      new Set<Id>{ top.Id, next.rows[0].Id }
    );
    Assert.areEqual(
      top.Id,
      AIApprovalController.inbox('Pending', top.Name, null, null).rows[0].Id
    );
    Assert.isTrue(
      AIApprovalController.inbox('Pending', 'absent', null, null).rows.isEmpty()
    );
    AIApprovalService.approve(one, null);
    AIApprovalService.cancelApproval(two);
    page = AIApprovalController.inbox('History', null, null, null);
    Assert.areEqual(0, page.pending);
    Assert.isTrue(page.more);
    top = page.rows[0];
    next = AIApprovalController.inbox(
      'History',
      null,
      top.LastModifiedDate,
      top.Id
    );
    Assert.areNotEqual(top.Id, next.rows[0].Id);
    Assert.areEqual(
      two,
      AIApprovalController.inbox('Cancelled', null, null, null).rows[0].Id
    );
  }
  @IsTest
  static void createReplayAndFiles() {
    AIApprovalService.Request req = request();
    ContentVersion version = new ContentVersion(
      Title = 'Review',
      PathOnClient = 'review.txt',
      VersionData = Blob.valueOf('Private body')
    );
    insert version;
    Id doc = [
      SELECT ContentDocumentId
      FROM ContentVersion
      WHERE Id = :version.Id
    ]
    .ContentDocumentId;
    req.artifactIds = new List<Id>{ doc };
    Id approvalId = AIApprovalService.createApproval(req);
    Assert.areEqual(approvalId, AIApprovalService.createApproval(req));
    AI_Approval__c row = AIApprovalService.getApproval(approvalId);
    Assert.areEqual('Pending', row.Status__c);
    Assert.isNotNull(row.Requested_At__c);
    Assert.areEqual(req.stepRunId, row.Step_Run__c);
    Assert.isTrue(row.Context_JSON__c.contains(String.valueOf(doc)));
    Assert.isFalse(row.Context_JSON__c.contains('Private body'));
    Assert.isFalse(
      row.getPopulatedFieldsAsMap().containsKey('Idempotency_Key__c')
    );
    req.instructions = 'Review Scope';
    invalid(req, 'Conflicting');
    req.instructions = 'Review scope';
    req.artifactIds.clear();
    invalid(req, 'Conflicting');
    Assert.areEqual(1, AIApprovalService.getPendingApprovals().size());
  }
  @IsTest
  static void validation() {
    AIApprovalService.Request req = request();
    req.approverId = null;
    invalid(req, 'active approver');
    req.approverId = [
      SELECT Id
      FROM User
      WHERE Alias = 'gateno' AND IsActive = FALSE
      LIMIT 1
    ]
    .Id;
    invalid(req, 'active approver');
    req = request();
    req.contextJson = '{"configuration":"hidden"}';
    invalid(req, 'context');
    req.contextJson = '{"summary":"Bearer example"}';
    invalid(req, 'context');
    req = request();
    req.runId = [SELECT Id FROM AI_Run__c WHERE Requirement__r.Name = 'Second']
    .Id;
    invalid(req, 'step');
    req.runId = null;
    invalid(req, 'Provide');
    blocked(null, 'inaccessible');
  }
  @IsTest
  static void approveOnce() {
    AIApprovalService.Request req = request();
    Id approvalId = AIApprovalService.createApproval(req);
    Assert.isTrue(AIApprovalService.validateApprover(approvalId));
    AI_Approval__c row = AIApprovalService.approve(approvalId, '  Good  ');
    Assert.areEqual('Approved', row.Status__c);
    Assert.areEqual(UserInfo.getUserId(), row.Decision_By__c);
    Assert.isNotNull(row.Decision_At__c);
    Datetime original = AIApprovalService.getApproval(approvalId)
      .Decision_At__c;
    Integer writes = Limits.getDmlStatements();
    Assert.areEqual(
      original,
      AIApprovalService.approve(approvalId, 'Good').Decision_At__c
    );
    AIApprovalService.cancelApproval(approvalId);
    Assert.areEqual(writes, Limits.getDmlStatements());
    blocked(approvalId, 'resolved');
    Assert.areEqual(approvalId, AIApprovalService.createApproval(req));
    Assert.areEqual(
      'Good',
      AIApprovalService.getApproval(approvalId).Comments__c
    );
    Assert.areEqual(0, AIApprovalService.getPendingApprovals().size());
  }
  @IsTest
  static void feedbackAndRevision() {
    AIApprovalService.Request req = request();
    Id first = AIApprovalService.createApproval(req);
    for (Boolean reject : new List<Boolean>{ true, false }) {
      try {
        if (reject)
          AIApprovalService.reject(first, ' \t\n');
        else
          AIApprovalService.requestChanges(first, null);
        Assert.fail('Missing feedback');
      } catch (AIApprovalService.ApprovalException e) {
        Assert.isTrue(e.getMessage().contains('Comments'));
      }
    }
    Assert.areEqual(
      'Changes Requested',
      AIApprovalService.requestChanges(first, 'Revise').Status__c
    );
    blocked(first, 'resolved');
    req.attempt++;
    Id second = AIApprovalService.createApproval(req);
    Assert.areNotEqual(first, second);
    Assert.areEqual(
      'Rejected',
      AIApprovalService.reject(second, 'Decline').Status__c
    );
    Assert.areEqual('Revise', AIApprovalService.getApproval(first).Comments__c);
  }
  @IsTest
  static void cancelAndStale() {
    AIApprovalService.Request req = request();
    Id first = AIApprovalService.createApproval(req);
    AIApprovalService.cancelApproval(first);
    AIApprovalService.cancelApproval(first);
    AI_Approval__c row = AIApprovalService.getApproval(first);
    Assert.areEqual('Cancelled', row.Status__c);
    Assert.isNull(row.Decision_By__c);
    Assert.isNull(row.Decision_At__c);
    blocked(first, 'resolved');
    req.attempt++;
    Id second = AIApprovalService.createApproval(req);
    Assert.areEqual('Completed', AIOrchestrationEngine.processOne(req.runId));
    blocked(second, 'eligible');
    invalid(req, 'eligible');
    AIApprovalService.cancelApproval(second);
    Assert.areEqual(
      'Cancelled',
      AIApprovalService.getApproval(second).Status__c
    );
  }
  @IsTest
  static void reviewerAccess() {
    User other = [
      SELECT Id
      FROM User
      WHERE Alias = 'gateyes' AND IsActive = TRUE
      LIMIT 1
    ];
    AIApprovalService.Request req = request();
    Id mine = AIApprovalService.createApproval(req);
    req.approverId = other.Id;
    req.attempt++;
    Id theirs = AIApprovalService.createApproval(req);
    Assert.isFalse(AIApprovalService.validateApprover(theirs));
    blocked(theirs, 'assigned');
    Assert.areEqual(mine, AIApprovalService.getPendingApprovals()[0].Id);
    insert as system new AI_Run__Share(
      ParentId = req.runId,
      UserOrGroupId = other.Id,
      AccessLevel = 'Read',
      RowCause = 'Manual'
    );
    insert as system new AI_Step_Run__Share(
      ParentId = req.stepRunId,
      UserOrGroupId = other.Id,
      AccessLevel = 'Read',
      RowCause = 'Manual'
    );
    System.runAs(other) {
      Assert.isFalse(
        AI_Approval__c.SObjectType.getDescribe(SObjectDescribeOptions.DEFERRED)
          .isUpdateable()
      );
      Assert.areEqual(1, AIApprovalService.getPendingApprovals().size());
      Assert.areEqual(theirs, AIApprovalService.getPendingApprovals()[0].Id);
      blocked(mine, 'inaccessible');
      Assert.areEqual(
        other.Id,
        AIApprovalService.approve(theirs, null).Decision_By__c
      );
    }
  }
}
