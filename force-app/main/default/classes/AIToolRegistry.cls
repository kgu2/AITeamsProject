public with sharing class AIToolRegistry {
  @TestVisible
  private static List<AI_Tool__mdt> fixtures;
  @TestVisible
  private static Map<String, AI_Tool__mdt> cache;
  public static AIToolHandler handler(String key) {
    if ('GITHUB'.equals(key))
      return new AIGitHubToolHandler();
    throw new AIToolTypes.ToolException('UNSUPPORTED_HANDLER');
  }
  public static Boolean validName(String value) {
    return value != null && Pattern.matches('[a-z][a-z0-9_]{0,63}', value);
  }
  private static Map<String, AI_Tool__mdt> rows() {
    if (cache == null) {
      List<AI_Tool__mdt> records = fixtures;
      // Trusted configuration without business data. System mode is deliberate:
      // AIToolExecutor checks the agent's own tool grants before every call.
      if (records == null)
        records = [
          SELECT
            DeveloperName,
            Tool_Name__c,
            Description__c,
            Category__c,
            Handler_Key__c,
            Input_Schema__c,
            Is_Active__c,
            Requires_Approval__c,
            Is_Read_Only__c,
            Requires_Project__c
          FROM AI_Tool__mdt
          WITH SYSTEM_MODE
          ORDER BY DeveloperName
          LIMIT 101
        ];
      if (records.size() > 100)
        throw new AIToolTypes.ToolException('REGISTRY_LIMIT');
      Map<String, AI_Tool__mdt> indexed = new Map<String, AI_Tool__mdt>();
      for (AI_Tool__mdt row : records) {
        String name = row.Tool_Name__c;
        if (indexed.containsKey(name))
          throw new AIToolTypes.ToolException('DUPLICATE_TOOL');
        indexed.put(name, row);
      }
      cache = indexed;
    }
    return cache;
  }
  public static AIToolTypes.Definition lookup(String name) {
    AI_Tool__mdt row = rows().get(name);
    if (row == null)
      throw new AIToolTypes.ToolException('UNKNOWN_TOOL');
    if (
      !validName(name) ||
      !name.equals(row.DeveloperName) ||
      String.isBlank(row.Category__c) ||
      String.isBlank(row.Description__c) ||
      String.isBlank(row.Input_Schema__c) ||
      String.isBlank(row.Handler_Key__c)
    )
      throw new AIToolTypes.ToolException('INVALID_METADATA');
    AIToolHandler implementation = handler(row.Handler_Key__c);
    AIToolTypes.Definition d = new AIToolTypes.Definition();
    d.name = name;
    d.category = row.Category__c;
    d.description = row.Description__c;
    d.handlerKey = row.Handler_Key__c;
    d.active = row.Is_Active__c == true;
    d.readOnly = row.Is_Read_Only__c == true;
    d.requiresProject = row.Requires_Project__c == true;
    d.requiresApproval = row.Requires_Approval__c != false;
    try {
      d.parameters = (Map<String, Object>) JSON.deserializeUntyped(
        row.Input_Schema__c
      );
      if (implementation.supports(d))
        return d;
    } catch (Exception ignored) {
      // A malformed schema never becomes a function definition.
    }
    throw new AIToolTypes.ToolException('INVALID_METADATA');
  }
  public static List<AIToolTypes.Definition> registered() {
    List<AIToolTypes.Definition> defs = new List<AIToolTypes.Definition>();
    for (String name : rows().keySet()) {
      try {
        defs.add(lookup(name));
      } catch (AIToolTypes.ToolException ignored) {
        // Invalid rows are unavailable. Direct lookup reports the configuration error.
      }
    }
    return defs;
  }
  public static Set<String> parse(String raw) {
    Set<String> names = new Set<String>();
    if (String.isBlank(raw))
      return names;
    try {
      if (raw.length() <= 4096) {
        List<Object> values = (List<Object>) JSON.deserializeUntyped(raw);
        if (values != null && values.size() <= 32) {
          for (Object item : values) {
            if (
              !(item instanceof String) ||
              !validName((String) item) ||
              !names.add((String) item)
            )
              throw new AIToolTypes.ToolException('INVALID_ASSIGNMENT');
          }
          return names;
        }
      }
    } catch (Exception ignored) {
    }
    throw new AIToolTypes.ToolException('INVALID_ASSIGNMENT');
  }
  public static void validateAssignments(
    List<AI_Agent__c> records,
    Map<Id, AI_Agent__c> prior
  ) {
    Set<String> accepted = new Set<String>();
    for (AI_Agent__c agent : records) {
      String raw = agent.Tool_Configuration__c;
      if (
        String.isBlank(raw) ||
        raw.equals(prior?.get(agent.Id)?.Tool_Configuration__c)
      )
        continue;
      try {
        for (String name : parse(raw)) {
          if (!accepted.contains(name) && !lookup(name).available())
            throw new AIToolTypes.ToolException('UNAVAILABLE');
          accepted.add(name);
        }
      } catch (AIToolTypes.ToolException e) {
        agent.Tool_Configuration__c.addError(
          'Select distinct active read-only tools in Agent Builder. ' +
          e.getMessage()
        );
      }
    }
  }
  public static Set<String> assignments(Id agentId) {
    if (agentId == null || agentId.getSObjectType() != AI_Agent__c.SObjectType)
      throw new AIToolTypes.ToolException('INVALID_AGENT');
    List<AI_Agent__c> agents = [
      SELECT Is_Active__c, Tool_Configuration__c
      FROM AI_Agent__c
      WHERE Id = :agentId
      WITH USER_MODE
    ];
    if (agents.isEmpty() || !agents[0].Is_Active__c)
      throw new AIToolTypes.ToolException('AGENT_UNAVAILABLE');
    return parse(agents[0].Tool_Configuration__c);
  }
  public static List<AIToolTypes.Definition> authorized(Id agentId) {
    Set<String> names = assignments(agentId);
    List<AIToolTypes.Definition> defs = new List<AIToolTypes.Definition>();
    if (!names.isEmpty())
      for (AIToolTypes.Definition d : registered())
        if (d.available() && names.contains(d.name))
          defs.add(d);
    return defs;
  }
  public static List<Map<String, Object>> functions(Id agentId) {
    List<Map<String, Object>> result = new List<Map<String, Object>>();
    for (AIToolTypes.Definition d : authorized(agentId))
      result.add(
        new Map<String, Object>{
          'name' => d.name,
          'description' => d.description,
          'parameters' => d.parameters
        }
      );
    return result;
  }
}
