@IsTest
private class AIApprovalTest {
  private static AI_Approval__c request() {
    AI_Run__c parent = new AI_Run__c();
    insert as system parent;
    AI_Step_Run__c step = new AI_Step_Run__c(Run__c = parent.Id);
    insert as system step;
    return new AI_Approval__c(
      Run__c = parent.Id,
      Step_Run__c = step.Id,
      Assigned_To__c = UserInfo.getUserId(),
      Requested_At__c = System.now().addMinutes(-1),
      Idempotency_Key__c = step.Id + ':1'
    );
  }

  private static void invalid(AI_Approval__c row, StatusCode expected) {
    Database.SaveResult result = row.Id == null
      ? Database.insert(row, false, AccessLevel.SYSTEM_MODE)
      : Database.update(row, false, AccessLevel.SYSTEM_MODE);
    Assert.isFalse(result.isSuccess());
    Assert.areEqual(expected, result.getErrors()[0].getStatusCode(), result.getErrors()[0].getMessage());
  }

  private static final StatusCode RULE = StatusCode.FIELD_CUSTOM_VALIDATION_EXCEPTION;

  @IsTest
  static void requestIntegrity() {
    AI_Approval__c row = request();
    AI_Approval__c other = request();
    Id parent = row.Run__c;
    row.Run__c = other.Run__c;
    invalid(row, RULE);
    row.Run__c = parent;
    row.Status__c = 'Unknown';
    invalid(row, StatusCode.INVALID_OR_NULL_FOR_RESTRICTED_PICKLIST);
    row.Status__c = 'Cancelled';
    invalid(row, RULE);
    row.Status__c = 'Pending';
    row.Decision_By__c = UserInfo.getUserId();
    invalid(row, RULE);
    row.Decision_By__c = null;
    row.Comments__c = 'Premature';
    invalid(row, RULE);
    row.Comments__c = null;
    row.Idempotency_Key__c = null;
    invalid(row, RULE);
    row.Idempotency_Key__c = 'missing-step';
    row.Step_Run__c = null;
    invalid(row, RULE);
  }

  @IsTest
  static void attemptsAndCancellation() {
    AI_Approval__c row = request();
    insert as system row;
    Assert.areEqual('Pending', [SELECT Status__c FROM AI_Approval__c WHERE Id = :row.Id WITH SYSTEM_MODE].Status__c);
    AI_Approval__c next = row.clone(false);
    invalid(next, StatusCode.DUPLICATE_VALUE);
    row.Status__c = 'Cancelled';
    update as system row;
    row.Status__c = 'Pending';
    invalid(row, RULE);
    next.Idempotency_Key__c += ':2';
    insert as system next;
    next.Idempotency_Key__c += ':3';
    invalid(next, RULE);
    Assert.areEqual(2, [SELECT COUNT() FROM AI_Approval__c WHERE Run__c = :row.Run__c WITH SYSTEM_MODE]);
  }

  @IsTest
  static void humanDecisions() {
    for (String outcome : new List<String>{ 'Approved', 'Rejected', 'Changes Requested' }) {
      AI_Approval__c row = request();
      insert as system row;
      row.Status__c = outcome;
      row.Comments__c = 'Reviewed';
      row.Decision_By__c = UserInfo.getUserId();
      invalid(row, RULE);
      row.Decision_By__c = null;
      row.Decision_At__c = System.now();
      invalid(row, RULE);
      row.Decision_By__c = UserInfo.getUserId();
      row.Comments__c = null;
      if (outcome != 'Approved') {
        invalid(row, RULE);
        row.Comments__c = 'Revise scope';
      }
      update as system row;
      row.Comments__c = 'Overwrite';
      invalid(row, RULE);
      row.Status__c = 'Pending';
      row.Decision_By__c = null;
      row.Decision_At__c = null;
      row.Comments__c = null;
      invalid(row, RULE);
      Assert.areEqual(outcome, [SELECT Status__c FROM AI_Approval__c WHERE Id = :row.Id WITH SYSTEM_MODE].Status__c);
    }
  }
}
