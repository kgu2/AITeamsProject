public with sharing class AIRequirementController {
  private static AuraHandledException handled(Exception e) {
    String msg = e instanceof AIRequirementService.InvalidRequestException
      ? e.getMessage()
      : 'Request failed. Check field values and record access, then refresh.';
    AuraHandledException err = new AuraHandledException(msg);
    err.setMessage(msg);
    return err;
  }
  @AuraEnabled
  public static List<AI_Requirement__c> search(
    String term,
    String status,
    String priority
  ) {
    try {
      return AIRequirementService.search(term, status, priority);
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static Map<String, Object> detail(Id recordId) {
    try {
      return AIRequirementService.detail(recordId);
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static Map<String, Object> saveDraft(
    AI_Requirement__c draft,
    String expected
  ) {
    try {
      return AIRequirementService.saveDraft(draft, expected);
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static List<AI_Run__c> history(Id recordId) {
    try {
      return AIRequirementService.history(recordId);
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static Map<String, Id> launch(
    Id recordId,
    String expected,
    Id priorRun
  ) {
    try {
      return AIRequirementService.launch(recordId, expected, priorRun);
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static List<AI_Workflow__c> catalog() {
    try {
      return AIRequirementService.catalog();
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static Map<String, Object> preview(Id workflowId) {
    try {
      return AIRequirementService.preview(workflowId);
    } catch (Exception e) {
      throw handled(e);
    }
  }
}
