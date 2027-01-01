public with sharing class AIToolExecutor {
  private static final Integer MAX_ATTEMPTS = 10;
  private static Integer attempts = 0;
  public static Boolean ready() {
    return attempts < MAX_ATTEMPTS;
  }
  public class Invocation {
    public String commitSha { get; private set; }
    public String treeSha { get; private set; }
    public String projectRevision { get; private set; }
    public String name { get; private set; }
    public Id projectId { get; private set; }
    public Id runId { get; private set; }
    public Id stepRunId { get; private set; }
    public Map<String, Object> args { get; private set; }
    private Invocation(AIToolTypes.Request req, AIToolTypes.Context ctx) {
      name = req.name;
      projectId = ctx.projectId;
      runId = ctx.runId;
      stepRunId = ctx.stepRunId;
      if (ctx.runId != null) {
        AIToolLoop.Snapshot snap = AIRunService.toolSnapshot(ctx);
        commitSha = snap.commitSha;
        treeSha = snap.treeSha;
        projectRevision = snap.revision;
      }
      args = req.arguments;
    }
  }
  private static Boolean valid(
    AIToolTypes.Definition d,
    Map<String, Object> args
  ) {
    if (args == null || args.size() > 8)
      return false;
    Map<String, Object> props = (Map<String, Object>) d.parameters.get(
      'properties'
    );
    for (Object key : (List<Object>) d.parameters.get('required'))
      if (!args.containsKey((String) key))
        return false;
    for (String key : args.keySet()) {
      if (!props.containsKey(key))
        return false;
      String kind = (String) ((Map<String, Object>) props.get(key)).get('type');
      Object value = args.get(key);
      if (kind == 'boolean') {
        if (!(value instanceof Boolean))
          return false;
      } else if (kind == 'string') {
        if (!(value instanceof String) || ((String) value).length() > 1024)
          return false;
      } else
        return false;
    }
    return true;
  }
  public static AIToolTypes.Result execute(
    AIToolTypes.Context ctx,
    AIToolTypes.Request req
  ) {
    Long started = DateTime.now().getTime();
    AIToolTypes.Result r = new AIToolTypes.Result();
    try {
      if (
        ++attempts > MAX_ATTEMPTS ||
        Limits.getLimitQueries() - Limits.getQueries() < 4 ||
        Limits.getLimitCpuTime() - Limits.getCpuTime() < 1000 ||
        Limits.getLimitHeapSize() - Limits.getHeapSize() < 2000000
      )
        r.fail('LIMIT_REACHED', 'Insufficient transaction budget.');
      else if (req == null || !AIToolRegistry.validName(req.name))
        r.fail('INVALID_REQUEST', 'Provide a registered tool name.');
      else {
        r = dispatch(ctx, req);
        if (r.success) {
          String payload = JSON.serialize(r.output);
          // Escaping can double the size of a file that is within its own limit.
          Integer maximum = AIGitHubToolHandler.fileIn(r.output) == null
            ? 16384
            : 45000;
          if (payload.length() > maximum) {
            r.truncated = true;
            r.fail('OUTPUT_LIMIT', 'Output exceeds the tool budget.');
          } else if (
            AIRepositoryPolicy.sensitive(payload) ||
            Pattern.compile(
                '(?i)github_pat_|gh[pousr]_[a-z0-9]{20,}|authorization[": ]+:?\\s*basic '
              )
              .matcher(payload)
              .find()
          )
            r.fail(
              'SENSITIVE_OUTPUT',
              'Possible credentials detected. Output withheld.'
            );
        }
      }
    } catch (AIToolTypes.ToolException e) {
      r.fail(e.getMessage(), 'Tool or agent configuration is unavailable.');
    } catch (QueryException e) {
      r.fail('ACCESS_DENIED', 'Check record and field access.');
    } catch (Exception e) {
      r.fail('EXECUTION_FAILED', 'Tool execution failed.');
    }
    if (AIToolRegistry.validName(req?.name))
      r.toolName = req.name;
    r.durationMs = DateTime.now().getTime() - started;
    return r;
  }
  private static AIToolTypes.Result dispatch(
    AIToolTypes.Context ctx,
    AIToolTypes.Request req
  ) {
    AIToolTypes.Result r = new AIToolTypes.Result();
    AIToolTypes.Definition d = AIToolRegistry.lookup(req.name);
    if (!d.active)
      return r.fail('INACTIVE_TOOL', 'Tool disabled.');
    if (d.requiresApproval)
      return r.fail('APPROVAL_REQUIRED', 'Approval execution unavailable.');
    if (!d.readOnly)
      return r.fail('WRITE_DENIED', 'Only read-only tools are supported.');
    if (ctx == null || ctx.agentId == null)
      return r.fail('MISSING_AGENT', 'Agent context required.');
    if (
      (ctx.runId != null ||
      ctx.stepRunId != null ||
      ctx.requirementId != null) && AIRunService.toolSnapshot(ctx) == null
    )
      return r.fail('CONTEXT_MISMATCH', 'Workflow context cannot be verified.');
    if (!AIToolRegistry.assignments(ctx.agentId).contains(d.name))
      return r.fail('NOT_AUTHORIZED', 'Agent has no grant for this tool.');
    if (!valid(d, req.arguments))
      return r.fail(
        'INVALID_ARGUMENTS',
        'Arguments do not match the tool schema.'
      );
    if (d.requiresProject && ctx.projectId == null)
      return r.fail('MISSING_PROJECT', 'Project context required.');
    if (
      ctx.projectId != null &&
      ctx.projectId.getSObjectType() != AI_Project__c.SObjectType
    )
      return r.fail('CONTEXT_MISMATCH', 'Invalid project identifier.');
    return AIToolRegistry.handler(d.handlerKey).run(new Invocation(req, ctx));
  }
}
