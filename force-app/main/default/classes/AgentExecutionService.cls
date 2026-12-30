public with sharing class AgentExecutionService {
  public static AINodeResult advanceTools(
    AIExecutionContext c,
    AI_Agent__c agent,
    LLMRequest request
  ) {
    return AIToolLoop.advance(c, agent, request);
  }
  // Match the Playground defaults. LLMService requires a resolved model.
  private static final String DEFAULT_MODEL = 'gpt-6-luna';
  private static final Integer DEFAULT_MAX_TOKENS = 2000;

  // Freeze defaults before storing an agent so later deployments cannot change a run.
  public static void resolveDefaults(AI_Agent__c agent) {
    if (String.isBlank(agent.Model__c))
      agent.Model__c = DEFAULT_MODEL;
    if (agent.Max_Output_Tokens__c == null)
      agent.Max_Output_Tokens__c = DEFAULT_MAX_TOKENS;
  }

  public static LLMResponse execute(
    Id agentId,
    String userPrompt,
    Map<String, String> variables
  ) {
    return send(prepare(agentId, userPrompt, variables));
  }

  public static LLMRequest prepare(
    Id agentId,
    String userPrompt,
    Map<String, String> variables
  ) {
    if (agentId == null || agentId.getSObjectType() != AI_Agent__c.SObjectType)
      throw new LLMException('Provide a valid AI Agent ID.');
    return buildRequest(findAgent(agentId, null), userPrompt, variables);
  }

  public static LLMResponse executeByKey(
    String agentKey,
    String userPrompt,
    Map<String, String> variables
  ) {
    if (String.isBlank(agentKey))
      throw new LLMException('Provide an agent key.');
    return send(
      buildRequest(findAgent(null, agentKey.trim()), userPrompt, variables)
    );
  }

  private static AI_Agent__c findAgent(Id agentId, String agentKey) {
    List<AI_Agent__c> agents;
    try {
      // Both lookup fields are non-null on persisted records.
      agents = [
        SELECT
          Id,
          Is_Active__c,
          Agent_Role__c,
          System_Prompt__c,
          User_Prompt_Template__c,
          Provider__c,
          Model__c,
          Max_Output_Tokens__c,
          Output_Format__c,
          Output_Schema__c,
          Tool_Configuration__c
        FROM AI_Agent__c
        WHERE Id = :agentId OR Agent_Key__c = :agentKey
        WITH USER_MODE
        LIMIT 1
      ];
    } catch (QueryException ex) {
      throw new LLMException('AI Agent configuration access denied.');
    }
    if (agents.isEmpty())
      throw new LLMException('AI Agent not found or inaccessible.');

    if (agents[0].Output_Format__c == 'GitHub Change Set')
      throw new LLMException(
        'Run GitHub Change Set agents in a workflow with a connected project.'
      );
    return agents[0];
  }

  public static LLMResponse send(LLMRequest request) {
    try {
      return LLMService.execute(request);
    } catch (LLMException ex) {
      throw ex;
    } catch (Exception ex) {
      throw new LLMException('Unable to complete the AI Agent request.');
    }
  }

  public static LLMRequest buildRequest(
    AI_Agent__c agent,
    String userPrompt,
    Map<String, String> variables
  ) {
    validateConfiguration(agent);
    return resolveRequest(agent, userPrompt, variables);
  }

  public static void validateConfiguration(AI_Agent__c agent) {
    if (!agent.Is_Active__c)
      throw new LLMException('AI Agent is inactive.');
    if (String.isBlank(agent.System_Prompt__c))
      throw new LLMException('AI Agent requires a system prompt.');
    if (agent.Provider__c != 'OpenAI')
      throw new LLMException('AI Agent requires a supported provider.');
    Boolean proposal = agent.Output_Format__c == 'GitHub Change Set';
    if (
      (!proposal &&
      !String.isBlank(agent.Output_Format__c) &&
      agent.Output_Format__c != 'Text') ||
      String.isNotBlank(agent.Output_Schema__c)
    )
      throw new LLMException(
        'Only text output is supported outside GitHub Change Set workflows. Leave Output Schema empty.'
      );
    // Validate snapshot syntax only. No tool definitions or calls enter the provider request.
    try {
      Set<String> grants = AIToolRegistry.parse(agent.Tool_Configuration__c);
      if (
        proposal &&
        (agent.Agent_Role__c != 'Developer' ||
        (!grants.contains('github_read_file') && !grants.contains('read_file')))
      )
        throw new LLMException(
          'GitHub Change Set requires the Developer role and read_file or github_read_file.'
        );
    } catch (AIToolTypes.ToolException ignored) {
      throw new LLMException('Invalid agent tools configuration.');
    }
  }

  private static LLMRequest resolveRequest(
    AI_Agent__c agent,
    String userPrompt,
    Map<String, String> variables
  ) {
    LLMRequest request = new LLMRequest();
    request.prompt = String.isBlank(agent.User_Prompt_Template__c)
      ? userPrompt
      : PromptTemplateService.resolve(agent.User_Prompt_Template__c, variables);
    if (String.isBlank(request.prompt))
      throw new LLMException('The resolved user prompt is blank.');
    request.instructions = agent.System_Prompt__c;
    request.provider = agent.Provider__c;
    request.model = String.isBlank(agent.Model__c)
      ? DEFAULT_MODEL
      : agent.Model__c.trim();
    request.maxOutputTokens = agent.Max_Output_Tokens__c?.intValue() ??
      DEFAULT_MAX_TOKENS;
    return request;
  }
}
