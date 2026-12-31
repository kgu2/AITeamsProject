public with sharing class AIProjectGitHubController {
  @AuraEnabled
  public static String ciWorkflows(Id recordId, String expected) {
    try {
      return AICiConfig.catalog(recordId, expected);
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static Map<String, Object> configureCI(
    Id recordId,
    String expected,
    String settings,
    Boolean inspection
  ) {
    try {
      AICiConfig.save(recordId, expected, settings, inspection);
      return AIProjectGitHubService.load(recordId);
    } catch (Exception e) {
      throw handled(e);
    }
  }
  private static AuraHandledException handled(Exception e) {
    if (e instanceof AIChangeSet.InvalidException)
      return new AuraHandledException('GitHub Actions: ' + e.getMessage());
    String message = e instanceof AIProjectGitHubService.InvalidRequestException
      ? e.getMessage()
      : 'Request failed. Check project and field access, then reload.';
    AuraHandledException result = new AuraHandledException(message);
    result.setMessage(message);
    return result;
  }
  @AuraEnabled
  public static Map<String, Object> load(Id recordId) {
    try {
      return AIProjectGitHubService.load(recordId);
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static Map<String, Object> save(
    Id recordId,
    String expected,
    Boolean enabled,
    String owner,
    String repo,
    String target
  ) {
    try {
      return AIProjectGitHubService.save(
        recordId,
        expected,
        enabled,
        owner,
        repo,
        target
      );
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static Map<String, Object> verify(Id recordId, String expected) {
    try {
      return AIProjectGitHubService.verify(recordId, expected);
    } catch (Exception e) {
      throw handled(e);
    }
  }
  @AuraEnabled
  public static Map<String, Object> branches(Id recordId, String expected) {
    try {
      return AIProjectGitHubService.branches(recordId, expected);
    } catch (Exception e) {
      throw handled(e);
    }
  }
}
