public with sharing class AIRunController {
  @AuraEnabled
  public static String testStatus(Id runId, Id stepId, Boolean refresh) {
    try {
      return AICiGate.view(runId, stepId, refresh);
    } catch (Exception e) {
      throw new AuraHandledException(
        'Test status unavailable. Check project and run access.'
      );
    }
  }
  @AuraEnabled
  public static void retryPull(Id runId, Id stepId) {
    try {
      AIRunService.retryPull(runId, stepId);
    } catch (Exception e) {
      throw new AuraHandledException(
        'Retry unavailable. Check the latest PR attempt, original approver, project access, deadline and retry limit.'
      );
    }
  }
  @AuraEnabled
  public static String pullStatus(Id runId, Id stepId, Boolean refresh) {
    try {
      return AIGitPull.status(runId, stepId, refresh);
    } catch (Exception e) {
      throw new AuraHandledException(
        'Cannot load pull request. Check access and reload the attempt.'
      );
    }
  }
  @AuraEnabled
  public static Map<String, Object> dashboard() {
    try {
      return AIRunMonitoringService.dashboard();
    } catch (Exception e) {
      throw new AuraHandledException(
        'Unable to load statistics. Check access and refresh.'
      );
    }
  }
  @AuraEnabled
  public static List<AI_Workflow__c> workflows() {
    try {
      return AIRunMonitoringService.workflows();
    } catch (Exception e) {
      throw new AuraHandledException(
        'Unable to load workflows. Check access and refresh.'
      );
    }
  }
  @AuraEnabled
  public static Map<String, Object> page(
    String term,
    String status,
    Id workflowId,
    Date startDay,
    Date endDay,
    Boolean byStart,
    Datetime beforeTime,
    Id beforeId
  ) {
    try {
      return AIRunMonitoringService.page(
        term,
        status,
        workflowId,
        startDay,
        endDay,
        byStart,
        beforeTime,
        beforeId
      );
    } catch (Exception e) {
      throw new AuraHandledException(
        'Unable to list runs. Check access and refresh.'
      );
    }
  }
  @AuraEnabled
  public static Map<String, Object> detail(Id runId, Boolean includePlan) {
    try {
      return AIRunMonitoringService.detail(runId, includePlan);
    } catch (Exception e) {
      throw new AuraHandledException(
        'Unable to open run. Check access and refresh.'
      );
    }
  }
  @AuraEnabled
  public static Map<String, Object> older(Id runId, Id beforeStep) {
    try {
      return AIRunMonitoringService.older(runId, beforeStep);
    } catch (Exception e) {
      throw new AuraHandledException('Unable to read earlier attempts.');
    }
  }
  @AuraEnabled
  public static Map<String, Object> inspect(Id runId, Id stepId) {
    try {
      return AIRunMonitoringService.inspect(runId, stepId);
    } catch (Exception e) {
      throw new AuraHandledException(
        'Unable to inspect attempt. Check access and refresh.'
      );
    }
  }
  @AuraEnabled
  public static void cancel(Id runId) {
    try {
      AIRunMonitoringService.cancel(runId);
    } catch (Exception e) {
      throw new AuraHandledException(
        'Unable to cancel run. Check access and refresh.'
      );
    }
  }
}
