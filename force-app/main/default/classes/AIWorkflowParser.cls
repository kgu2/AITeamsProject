public class AIWorkflowParser {
  public class ParseException extends Exception {
    public String nodeId;
  }
  private static final Set<String> TYPES = new Set<String>{
    'start',
    'agent',
    'decision',
    'approval',
    'runAutomatedTests',
    'publishChanges',
    'createPullRequest',
    'action',
    'external_job',
    'end'
  };
  private static String optionalText(Object value) {
    if (value != null && !(value instanceof String))
      throw new ParseException('Expected a string.');
    return (String) value;
  }
  private static void checkKeys(Map<String, Object> data, Set<String> allowed) {
    if (data == null || !allowed.containsAll(data.keySet()))
      throw new ParseException(
        'Missing object or unexpected property. Use named transitions.'
      );
  }
  public static AIWorkflowDefinition parse(String source) {
    AIWorkflowDefinition d = new AIWorkflowDefinition();
    String nodeId;
    try {
      JSONParser tokens = JSON.createParser(source);
      if (tokens.nextToken() != JSONToken.START_OBJECT)
        throw new ParseException(
          'Malformed workflow JSON. Expected an object.'
        );
      tokens.skipChildren();
      if (tokens.nextToken() != null)
        throw new ParseException(
          'Malformed workflow JSON. Unexpected trailing content.'
        );
      Map<String, Object> root = (Map<String, Object>) JSON.deserializeUntyped(
        source
      );
      checkKeys(root, new Set<String>{ 'schemaVersion', 'startNode', 'nodes' });
      if (
        !(root.get('schemaVersion') instanceof Integer) ||
        (Integer) root.get('schemaVersion') != 1
      )
        throw new ParseException('Only schemaVersion 1 is supported.');
      d.schemaVersion = 1;
      d.startNode = optionalText(root.get('startNode'));
      Set<String> ids = new Set<String>();
      if (root.get('nodes') == null)
        throw new ParseException('Provide a nodes array.');
      for (Object item : (List<Object>) root.get('nodes')) {
        nodeId = null;
        Map<String, Object> data = (Map<String, Object>) item;
        checkKeys(
          data,
          new Set<String>{
            'id',
            'type',
            'label',
            'agentKey',
            'config',
            'transitions',
            'outcome'
          }
        );
        AIWorkflowDefinition.Node n = new AIWorkflowDefinition.Node();
        n.id = optionalText(data.get('id'));
        nodeId = n.id;
        if (
          String.isBlank(n.id) ||
          n.id.length() > 100 ||
          !n.id.equals(n.id.trim())
        )
          throw new ParseException(
            'Provide a nonblank node ID up to 100 characters without surrounding spaces.'
          );
        if (!ids.add(n.id.toLowerCase()))
          throw new ParseException('Duplicate node ID.');
        n.type = optionalText(data.get('type'));
        if (!TYPES.contains(n.type))
          throw new ParseException('Unknown node type.');
        n.label = optionalText(data.get('label'));
        n.agentKey = optionalText(data.get('agentKey'));
        n.outcome = optionalText(data.get('outcome'));
        if (data.containsKey('config'))
          n.config = (Map<String, Object>) data.get('config');
        if (n.config == null)
          throw new ParseException('Expected a configuration object.');
        if (data.containsKey('transitions')) {
          Map<String, Object> edges = (Map<String, Object>) data.get(
            'transitions'
          );
          for (String key : edges.keySet())
            n.transitions.put(key, optionalText(edges.get(key)));
        }
        d.nodes.add(n);
      }
      return d;
    } catch (ParseException e) {
      e.nodeId = nodeId;
      throw e;
    } catch (Exception e) {
      ParseException bad = new ParseException(
        'Malformed workflow JSON or invalid property type.'
      );
      bad.nodeId = nodeId;
      throw bad;
    }
  }
}
