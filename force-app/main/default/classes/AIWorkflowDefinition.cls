public class AIWorkflowDefinition {
  public Integer schemaVersion;
  public String startNode;
  public List<Node> nodes = new List<Node>();
  public class Node {
    public String id;
    public String type;
    public String label;
    public String agentKey;
    public Map<String, Object> config = new Map<String, Object>();
    public Map<String, String> transitions = new Map<String, String>();
    public String outcome;
  }
  public Node getNode(String id) {
    for (Node n : nodes)
      if (n.id.equals(id))
        return n;
    return null;
  }
}
