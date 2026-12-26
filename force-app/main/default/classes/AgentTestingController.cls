public with sharing class AgentTestingController {
  @AuraEnabled
  public static Map<String, String> previewPrompt(
    Id agentId,
    String userPrompt,
    Map<String, String> variables
  ) {
    try {
      LLMRequest request = AgentExecutionService.prepare(
        agentId,
        userPrompt,
        inputs(variables)
      );
      return new Map<String, String>{
        'systemPrompt' => request.instructions,
        'userPrompt' => request.prompt
      };
    } catch (Exception ex) {
      throw handled(ex);
    }
  }

  @AuraEnabled
  public static AIPlaygroundResponse executeAgent(
    Id agentId,
    String userPrompt,
    Map<String, String> variables
  ) {
    try {
      return new AIPlaygroundResponse(
        AgentExecutionService.execute(agentId, userPrompt, inputs(variables))
      );
    } catch (Exception ex) {
      throw handled(ex);
    }
  }

  // Omit empty answers so the resolver identifies the first missing required slot.
  private static Map<String, String> inputs(Map<String, String> variables) {
    Map<String, String> values = new Map<String, String>();
    if (variables != null) {
      for (String key : variables.keySet()) {
        if (String.isNotBlank(variables.get(key)))
          values.put(key, variables.get(key));
      }
    }
    return values;
  }

  private static AuraHandledException handled(Exception ex) {
    String message = ex instanceof LLMException
      ? ex.getMessage()
      : 'Unable to test this agent. Check your configuration and access.';
    AuraHandledException error = new AuraHandledException(message);
    error.setMessage(message);
    return error;
  }
}
