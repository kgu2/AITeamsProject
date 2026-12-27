public class AIApprovalOutput {
  @AuraEnabled
  public String body { get; set; }
  @AuraEnabled
  public Id versionId { get; set; }
  @AuraEnabled
  public String title { get; set; }
  @AuraEnabled
  public Integer bytes { get; set; }
}
