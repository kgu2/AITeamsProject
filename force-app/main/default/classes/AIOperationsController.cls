public with sharing class AIOperationsController {
  @AuraEnabled
  public static Map<String, Object> overview(
    Integer days,
    Boolean largestFirst
  ) {
    try {
      return AIOperationsService.overview(days, largestFirst);
    } catch (Exception e) {
      throw new AuraHandledException(
        'Unable to load usage and limits. Check access and refresh.'
      );
    }
  }

  @AuraEnabled
  public static Map<String, Object> build(Id runId) {
    try {
      return AIOperationsService.build(runId);
    } catch (Exception e) {
      throw new AuraHandledException(
        'Unable to load this build. Check access and refresh.'
      );
    }
  }
}
