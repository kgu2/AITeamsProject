// What the agents of one build did and do, for the Agent Office tab. Reads
// saved runs and steps only. A running step shows what it has saved so far.
public with sharing class AIOfficeService {
  @TestVisible
  private static Integer stepRows = 100;
  // The part of Tool_Trace__c that is needed here. It holds messages that
  // AgentOps wrote itself, never text of a model or of a repository file.
  private class Trace {
    List<String> events;
  }
  public static List<Object> builds() {
    List<Object> result = new List<Object>();
    for (AI_Run__c r : [
      SELECT Id, Name, Requirement__r.Name, Status__c, Started_At__c
      FROM AI_Run__c
      WHERE
        Workflow__c != NULL
        AND Requirement__c != NULL
        AND Status__c != NULL
        AND Started_At__c != NULL
      WITH USER_MODE
      ORDER BY Started_At__c DESC, Id DESC
      LIMIT 20
    ])
      result.add(
        new Map<String, Object>{
          'id' => r.Id,
          'run' => r.Name,
          'name' => r.Requirement__r.Name,
          'status' => r.Status__c,
          'started' => r.Started_At__c
        }
      );
    return result;
  }
  public static Map<String, Object> watch(Id runId) {
    AI_Run__c r = [
      SELECT
        Id,
        Name,
        Requirement__r.Name,
        Status__c,
        Started_At__c,
        Completed_At__c,
        Total_Tokens__c,
        Workflow_Snapshot__c
      FROM AI_Run__c
      WHERE
        Id = :runId
        AND Workflow__c != NULL
        AND Requirement__c != NULL
        AND Status__c != NULL
      WITH USER_MODE
    ];
    return new Map<String, Object>{
      'id' => r.Id,
      'run' => r.Name,
      'name' => r.Requirement__r.Name,
      'status' => r.Status__c,
      'started' => r.Started_At__c,
      'completed' => r.Completed_At__c,
      'tokens' => r.Total_Tokens__c ?? 0,
      // The clock of the browser can differ.
      'now' => System.now(),
      'team' => team(r.Workflow_Snapshot__c),
      'steps' => steps(r.Id)
    };
  }
  // Every agent of the saved workflow, also those that did not start yet.
  private static List<Object> team(String snapshot) {
    Map<String, String> names = new Map<String, String>();
    if (String.isNotBlank(snapshot))
      for (AIWorkflowDefinition.Node n : AIWorkflowParser.parse(snapshot).nodes)
        if (n.type == 'agent' && !names.containsKey(n.agentKey))
          names.put(n.agentKey, n.label ?? n.agentKey);
    List<String> keys = new List<String>(names.keySet());
    for (AI_Agent__c a : [
      SELECT Name, Agent_Key__c
      FROM AI_Agent__c
      WHERE Agent_Key__c IN :keys
      WITH USER_MODE
    ])
      names.put(a.Agent_Key__c, a.Name);
    List<Object> result = new List<Object>();
    for (String key : keys)
      result.add(
        new Map<String, Object>{ 'key' => key, 'name' => names.get(key) }
      );
    return result;
  }
  private static List<Object> steps(Id runId) {
    List<Object> result = new List<Object>();
    for (AI_Step_Run__c s : [
      SELECT
        Id,
        Agent__r.Agent_Key__c,
        Node_Type__c,
        Status__c,
        Outcome__c,
        Error_Code__c,
        Started_At__c,
        Completed_At__c,
        Total_Tokens__c,
        Tool_Trace__c
      FROM AI_Step_Run__c
      WHERE
        Run__c = :runId
        AND Started_At__c != NULL
        AND Node_Type__c NOT IN ('start', 'end', 'decision')
      WITH USER_MODE
      ORDER BY Sequence__c DESC, Attempt_Number__c DESC
      LIMIT :stepRows
    ]) {
      Map<String, Object> row = new Map<String, Object>{
        'id' => s.Id,
        'type' => s.Node_Type__c,
        'key' => s.Agent__r?.Agent_Key__c,
        'status' => s.Status__c,
        'outcome' => s.Outcome__c,
        'code' => s.Error_Code__c,
        'started' => s.Started_At__c,
        'completed' => s.Completed_At__c,
        'tokens' => s.Total_Tokens__c ?? 0,
        'events' => events(s.Tool_Trace__c)
      };
      // The newest steps were read. The screen needs them in their order.
      if (result.isEmpty())
        result.add(row);
      else
        result.add(0, row);
    }
    return result;
  }
  private static List<String> events(String trace) {
    if (String.isBlank(trace))
      return new List<String>();
    try {
      return ((Trace) JSON.deserialize(trace, Trace.class)).events ??
        new List<String>();
    } catch (JSONException ignored) {
      // The step is still shown, without its details.
      return new List<String>();
    }
  }
}
