public with sharing class AIWorkflowController {
  @AuraEnabled
  public static Map<String, Object> workspace() {
    try {
      return new Map<String, Object>{
        'workflows' => [
          SELECT
            Id,
            Name,
            Workflow_Key__c,
            Developer_Key__c,
            Version__c,
            Status__c,
            Is_Active__c,
            LastModifiedDate
          FROM AI_Workflow__c
          WITH USER_MODE
          ORDER BY LastModifiedDate DESC, Id
        ],
        'agents' => [
          SELECT Name, Agent_Key__c, Provider__c, Model__c, Output_Format__c
          FROM AI_Agent__c
          WHERE Is_Active__c = TRUE
          WITH USER_MODE
          ORDER BY Name
        ],
        'createable' => AI_Workflow__c.SObjectType.getDescribe(
            SObjectDescribeOptions.DEFERRED
          )
          .isCreateable(),
        'manager' => FeatureManagement.checkPermission('Manage_AI_Workflows')
      };
    } catch (Exception e) {
      throw handled(e);
    }
  }
  // Compare the actual editable content even for changes within one timestamp tick.
  private static String revision(AI_Workflow__c w) {
    return EncodingUtil.convertToHex(
      Crypto.generateDigest(
        'SHA-256',
        Blob.valueOf(
          JSON.serialize(
            new List<Object>{
              w.Id,
              w.Name,
              w.Description__c,
              w.Workflow_Key__c,
              w.Developer_Key__c,
              w.Version__c,
              w.Status__c,
              w.Is_Active__c,
              w.Definition_JSON__c,
              w.Max_Steps__c,
              w.Max_Retries__c
            }
          )
        )
      )
    );
  }
  @AuraEnabled
  public static Map<String, Object> editor(Id workflowId) {
    try {
      AI_Workflow__c w = AIWorkflowService.details(workflowId);
      Id actor = UserInfo.getUserId();
      UserRecordAccess access = [
        SELECT RecordId, HasEditAccess
        FROM UserRecordAccess
        WHERE UserId = :actor AND RecordId = :workflowId
        WITH USER_MODE
      ];
      return new Map<String, Object>{
        'record' => w,
        'revision' => revision(w),
        'editable' => access.HasEditAccess &&
        AI_Workflow__c.SObjectType.getDescribe(SObjectDescribeOptions.DEFERRED)
          .isUpdateable()
      };
    } catch (Exception e) {
      throw handled(e);
    }
  }
  private static AI_Workflow__c checked(Id workflowId, String expected) {
    AI_Workflow__c locked = [
      SELECT Id
      FROM AI_Workflow__c
      WHERE Id = :workflowId
      WITH USER_MODE
      FOR UPDATE
    ];
    AI_Workflow__c w = AIWorkflowService.details(locked.Id);
    if (w.Status__c != 'Draft' || !revision(w).equals(expected))
      throw new AIWorkflowService.WorkflowException(
        'This draft changed or is no longer editable. Copy your changes and refresh.'
      );
    return w;
  }
  @AuraEnabled
  public static Id saveDraft(AI_Workflow__c draft, String expected) {
    try {
      Boolean creating = draft.Id == null;
      AI_Workflow__c current = creating ? null : checked(draft.Id, expected);
      String family = draft.Workflow_Key__c?.trim();
      if (
        String.isBlank(draft.Name) ||
        String.isBlank(family) ||
        !Pattern.matches('[A-Za-z0-9_]{1,142}', family)
      )
        throw new AIWorkflowService.WorkflowException(
          'Provide a name and a family key using letters, digits or underscores.'
        );
      if (!creating && !current.Workflow_Key__c.equals(family))
        throw new AIWorkflowService.WorkflowException(
          'The family key is fixed after creation.'
        );
      AIWorkflowParser.parse(draft.Definition_JSON__c);
      AI_Workflow__c patch = new AI_Workflow__c(
        Id = draft.Id,
        Name = draft.Name.trim(),
        Description__c = draft.Description__c,
        Definition_JSON__c = draft.Definition_JSON__c,
        Max_Steps__c = draft.Max_Steps__c,
        Max_Retries__c = draft.Max_Retries__c
      );
      if (creating) {
        patch.Workflow_Key__c = family;
        patch.Developer_Key__c = family + '_V1';
        patch.Version__c = 1;
        patch.Status__c = 'Draft';
        patch.Is_Active__c = false;
        insert as user patch;
      } else
        update as user patch;
      return patch.Id;
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static AIWorkflowValidator.Result validateDefinition(
    String source,
    Decimal steps,
    Decimal retries
  ) {
    try {
      return AIWorkflowValidator.validate(
        new AI_Workflow__c(
          Definition_JSON__c = source,
          Max_Steps__c = steps,
          Max_Retries__c = retries
        )
      );
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static AIWorkflowValidator.Result publishReviewed(
    Id workflowId,
    String expected
  ) {
    try {
      checked(workflowId, expected);
      return AIWorkflowService.publish(workflowId);
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static void archiveWorkflow(Id workflowId) {
    try {
      AIWorkflowService.archive(workflowId);
    } catch (Exception e) {
      throw handled(e);
    }
  }
  private static AuraHandledException handled(Exception e) {
    return new AuraHandledException(
      e instanceof AIWorkflowService.WorkflowException ||
        e instanceof AIWorkflowParser.ParseException
        ? e.getMessage()
        : 'Workflow operation failed. Check record access, permissions and version conflicts.'
    );
  }
  @AuraEnabled(cacheable=true)
  public static AI_Workflow__c getWorkflow(Id workflowId) {
    try {
      return AIWorkflowService.details(workflowId);
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static AIWorkflowValidator.Result validateWorkflow(Id workflowId) {
    try {
      return AIWorkflowService.validateDraft(workflowId);
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static AIWorkflowValidator.Result publishWorkflow(Id workflowId) {
    try {
      return AIWorkflowService.publish(workflowId);
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static Id createDraftVersion(Id workflowId) {
    try {
      return AIWorkflowService.cloneDraft(workflowId);
    } catch (Exception e) {
      throw handled(e);
    }
  }
}
