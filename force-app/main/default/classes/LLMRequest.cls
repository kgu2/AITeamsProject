public class LLMRequest {
  public List<Map<String, Object>> tools;
  public String toolChoice;
  public Map<String, Object> responseFormat;
  public List<Turn> history;
  public class Turn {
    public String continuation;
    public List<ToolOutput> results = new List<ToolOutput>();
  }
  public class ToolOutput {
    public String callId;
    public String output;
  }
  public String provider;
  public String model;
  public String instructions;
  public String prompt;
  public Integer maxOutputTokens;
  public Decimal temperature;
  public Decimal topP;
}
