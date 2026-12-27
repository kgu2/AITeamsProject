public class AIDecisionNodeHandler implements AINodeHandler {
  private static final Set<String> paths = new Set<String>{
    'requirement.priority',
    'requirement.description',
    'requirement.acceptanceCriteria',
    'requirement.additionalContext',
    'usage.totalTokens',
    'usage.inputTokens',
    'usage.outputTokens',
    'sequence'
  };
  private static Boolean numeric(Object v) {
    return v instanceof Integer ||
      v instanceof Long ||
      v instanceof Decimal ||
      v instanceof Double;
  }
  public static void check(
    AIWorkflowDefinition.Node node,
    AIWorkflowDefinition d
  ) {
    Map<String, Object> cfg = node.config;
    String path = cfg.get('path') instanceof String
      ? (String) cfg.get('path')
      : null;
    String op = cfg.get('operator') instanceof String
      ? (String) cfg.get('operator')
      : null;
    Object value = cfg.get('value');
    Boolean valid = paths.contains(path);
    if (
      path != null &&
      Pattern.matches('outputs[.][A-Za-z0-9_-]+[.]outcome', path)
    ) {
      String key = path.split('[.]')[1];
      valid = !key.equals(node.id) && d.getNode(key) != null;
    }
    if (!valid)
      throw new AIExecutionContext.ExecutionException('Invalid decision path.');
    if (
      !new Set<String>{
          'equals',
          'notEquals',
          'greaterThan',
          'lessThan',
          'exists'
        }
        .contains(op)
    )
      throw new AIExecutionContext.ExecutionException(
        'Invalid decision operator.'
      );
    Boolean isNumeric = path.startsWith('usage.') || path == 'sequence';
    if (op == 'exists') {
      if (cfg.size() != 2)
        throw new AIExecutionContext.ExecutionException(
          'exists accepts only path and operator.'
        );
    } else if (
      cfg.size() != 3 ||
      value == null ||
      (isNumeric ? !numeric(value) : !(value instanceof String)) ||
      (!isNumeric && (op == 'greaterThan' || op == 'lessThan'))
    )
      throw new AIExecutionContext.ExecutionException(
        'Incompatible decision value.'
      );
  }
  public AINodeResult execute(
    AIExecutionContext c,
    AIWorkflowDefinition.Node n
  ) {
    check(n, c.workflow);
    String path = (String) n.config.get('path'),
      op = (String) n.config.get('operator');
    Object value = n.config.get('value'), actual;
    switch on path {
      when 'requirement.priority' {
        actual = c.requirement.Priority__c;
      }
      when 'requirement.description' {
        actual = c.requirement.Description__c;
      }
      when 'requirement.acceptanceCriteria' {
        actual = c.requirement.Acceptance_Criteria__c;
      }
      when 'requirement.additionalContext' {
        actual = c.requirement.Additional_Context__c;
      }
      when 'usage.totalTokens' {
        actual = c.totalTokens;
      }
      when 'usage.inputTokens' {
        actual = c.inputTokens;
      }
      when 'usage.outputTokens' {
        actual = c.outputTokens;
      }
      when 'sequence' {
        actual = c.sequence;
      }
      when else {
        actual = c.outputs.get(path.split('[.]')[1])?.outcome;
      }
    }
    Boolean match = actual != null;
    if (op != 'exists') {
      if (actual == null)
        throw new AIExecutionContext.ExecutionException(
          'Decision value is missing.'
        );
      if (actual instanceof String)
        match = ((String) actual).equals((String) value);
      else {
        Decimal leftValue = Decimal.valueOf(String.valueOf(actual)),
          rightValue = Decimal.valueOf(String.valueOf(value));
        match = op == 'greaterThan'
          ? leftValue > rightValue
          : op == 'lessThan' ? leftValue < rightValue : leftValue == rightValue;
      }
      if (op == 'notEquals')
        match = !match;
    }
    AINodeResult r = new AINodeResult(match ? 'match' : 'otherwise');
    r.input = JSON.serialize(n.config);
    return r;
  }
}
