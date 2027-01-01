public class LLMResponse {
  public class ToolCall {
    public String callId;
    public String name;
    public String arguments;
  }
  public List<ToolCall> calls = new List<ToolCall>();
  public String continuation;
  public String provider;
  public String model;
  public String responseId;
  public String outputText;
  public Integer inputTokens;
  public Integer outputTokens;
  public Integer totalTokens;
  public Integer cachedTokens;
  public Long durationMs;
  public String status;
}
