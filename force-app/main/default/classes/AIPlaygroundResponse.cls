public class AIPlaygroundResponse {
  @AuraEnabled
  public String outputText { get; private set; }
  @AuraEnabled
  public String model { get; private set; }
  @AuraEnabled
  public Integer inputTokens { get; private set; }
  @AuraEnabled
  public Integer outputTokens { get; private set; }
  @AuraEnabled
  public Integer totalTokens { get; private set; }
  @AuraEnabled
  public Long durationMs { get; private set; }
  @AuraEnabled
  public String status { get; private set; }

  public AIPlaygroundResponse(LLMResponse result) {
    outputText = result.outputText;
    model = result.model;
    inputTokens = result.inputTokens;
    outputTokens = result.outputTokens;
    totalTokens = result.totalTokens;
    durationMs = result.durationMs;
    status = result.status;
  }
}
