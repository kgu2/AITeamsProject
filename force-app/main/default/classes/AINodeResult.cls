public class AINodeResult {
  public AIGitPublication.State publication;
  public String implementationPatch;
  // Saved as its own File beside the step output.
  public String publicationResult;
  public Boolean checkpoint = false;
  public Integer delayMinutes = 0;
  public String status = 'Completed', outcome, error, input, nextNode;
  public Boolean waiting = false, terminal = false, fatal = false;
  public Integer inputTokens = 0, outputTokens = 0, totalTokens = 0;
  public AIExecutionContext.NodeOutput output = new AIExecutionContext.NodeOutput();
  public Map<String, String> metadata = new Map<String, String>();
  public AINodeResult(String name) {
    outcome = name;
    output.outcome = name;
  }
  public static AINodeResult failure(String message, Boolean stop) {
    AINodeResult r = new AINodeResult('failure');
    r.status = 'Failed';
    r.error = message;
    r.fatal = stop;
    return r;
  }
}
