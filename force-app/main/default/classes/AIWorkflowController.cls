public with sharing class AIWorkflowController {
  private static AuraHandledException handled(Exception e) {
    return new AuraHandledException(
      e instanceof AIWorkflowService.WorkflowException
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
