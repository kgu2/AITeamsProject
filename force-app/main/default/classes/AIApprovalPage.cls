public with sharing class AIApprovalPage {
  @AuraEnabled
  public Integer pending { get; set; }
  @AuraEnabled
  public List<AI_Approval__c> rows { get; set; }
  @AuraEnabled
  public Boolean more { get; set; }
}
