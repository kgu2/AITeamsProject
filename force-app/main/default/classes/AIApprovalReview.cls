public class AIApprovalReview {
  @AuraEnabled
  public List<AIApprovalService.Choice> targets { get; set; }
  @AuraEnabled
  public AIApprovalService.Escalation escalation { get; set; }
  @AuraEnabled
  public String selectedCategory { get; set; }
  @AuraEnabled
  public String selectedTarget { get; set; }
  @AuraEnabled
  public String targetAgent { get; set; }
  @AuraEnabled
  public Id targetStepId { get; set; }
  @AuraEnabled
  public Integer revisionNumber { get; set; }
  @AuraEnabled
  public Integer maxRevisions { get; set; }
  @AuraEnabled
  public Integer remainingRevisions { get; set; }
  @AuraEnabled
  public AI_Approval__c approval { get; set; }
  @AuraEnabled
  public String approvalName { get; set; }
  @AuraEnabled
  public String runName { get; set; }
  @AuraEnabled
  public String stepName { get; set; }
  @AuraEnabled
  public String reviewer { get; set; }
  @AuraEnabled
  public String decidedBy { get; set; }
  @AuraEnabled
  public Boolean canDecide { get; set; }
  @AuraEnabled
  public List<AI_Step_Run__c> sources { get; set; }
}
