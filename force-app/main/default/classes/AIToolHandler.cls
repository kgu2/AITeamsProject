public interface AIToolHandler {
  Boolean supports(AIToolTypes.Definition definition);
  AIToolTypes.Result run(AIToolExecutor.Invocation invocation);
}
