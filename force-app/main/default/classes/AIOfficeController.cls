public with sharing class AIOfficeController {
  @AuraEnabled
  public static List<Object> builds() {
    try {
      return AIOfficeService.builds();
    } catch (Exception e) {
      throw new AuraHandledException(
        'Unable to list the builds. Check access and refresh.'
      );
    }
  }
  @AuraEnabled
  public static Map<String, Object> watch(Id runId) {
    try {
      return AIOfficeService.watch(runId);
    } catch (Exception e) {
      throw new AuraHandledException(
        'Unable to load this build. Check access and refresh.'
      );
    }
  }
}
