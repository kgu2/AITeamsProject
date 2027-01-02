public with sharing class AIBuildController {
  private static AuraHandledException handled(Exception e) {
    String message = e instanceof AIBuildService.BuildException ||
      e instanceof AIRequirementService.InvalidRequestException
      ? e.getMessage()
      : 'This is not available right now. Refresh the page or ask your administrator.';
    AuraHandledException result = new AuraHandledException(message);
    result.setMessage(message);
    return result;
  }
  @AuraEnabled
  public static Map<String, Object> home() {
    try {
      return AIBuildService.home();
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static Id start(Id projectId, String request, String details) {
    try {
      return AIBuildService.start(projectId, request, details);
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static Id retry(Id runId) {
    try {
      return AIBuildService.retry(runId);
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static void resume(Id runId) {
    try {
      AIBuildService.resume(runId);
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static Map<String, Object> progress(Id runId) {
    try {
      return AIBuildService.progress(runId);
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static Map<String, Object> delivery(Id runId) {
    try {
      return AIBuildDelivery.check(runId);
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static String result(Id runId, Id stepId) {
    try {
      return AIBuildService.result(runId, stepId);
    } catch (Exception e) {
      throw handled(e);
    }
  }
}
