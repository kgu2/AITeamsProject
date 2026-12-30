// Metadata only. Source, prompts and provider continuation items stay out of Tool_Trace__c.
public with sharing class AIContextTrace {
  public class Activity {
    public Integer round;
    public Long durationMs;
    public String tool, path, query, status, blobSha, sourceCallId;
    public Boolean cached, truncated, compacted = false;
  }
  public static String safePath(String value) {
    if (value == null)
      return null;
    if (value == '' || value == '/')
      return '/';
    if (
      !Pattern.matches('[a-zA-Z0-9_./ +@-]{1,180}', value) ||
      AIRepositoryPolicy.blocked(value) ||
      AIRepositoryPolicy.sensitive(value) ||
      Pattern.compile(
          '(?i)(password|secret|token|authorization|api[_-]?key|private[_-]?key)'
        )
        .matcher(value)
        .find()
    )
      return '[redacted]';
    return value;
  }
  public static String blobId(String value) {
    return value != null && Pattern.matches('[0-9a-fA-F]{40}', value)
      ? value
      : null;
  }
  // Keep short code identifiers only. Free text and opaque values stay private.
  public static String searchTerm(Object raw) {
    if (!(raw instanceof String))
      return '[redacted]';
    String term = (String) raw;
    if (
      term.length() > 32 ||
      !Pattern.matches('[a-zA-Z][a-z]+[A-Z][a-zA-Z]+', term)
    )
      return '[redacted]';
    return safePath(term);
  }
  public static Map<String, Object> baseline(AIExecutionContext c) {
    AIToolLoop.Snapshot snap = c?.fix?.target ?? c?.repository;
    if (snap == null)
      return null;
    return new Map<String, Object>{
      'repository' => safePath(snap.owner + '/' + snap.repo),
      'branch' => safePath(snap.branch),
      'commitSha' => snap.commitSha,
      'initializedAt' => snap.initializedAt,
      'status' => snap.status ??
        (snap.commitSha == null ? 'PENDING' : 'PINNED'),
      'instructionPath' => 'AGENTS.md',
      'instructionStatus' => snap.instructionStatus ?? 'NOT_RECORDED',
      'instructionBlobSha' => blobId(snap.instructionBlobSha)
    };
  }
  public static void record(
    AIToolLoop.State s,
    String id,
    String name,
    String path,
    AIToolTypes.Result result,
    Boolean cached,
    String source
  ) {
    if (s.activity == null)
      s.activity = new Map<String, Activity>();
    Activity entry = new Activity();
    entry.tool = name;
    entry.round = s.rounds;
    entry.durationMs = result.durationMs ?? 0L;
    entry.status = result.success ? 'OK' : result.errorCode;
    entry.path = safePath(path);
    entry.cached = cached;
    entry.sourceCallId = source;
    entry.truncated = result.truncated;
    if (name == 'search_code')
      entry.query = '[redacted]';
    if (result.success && (name == 'read_file' || name == 'github_read_file')) {
      if (cached)
        entry.blobSha = source == null
          ? blobId(s.instructionBlobSha)
          : s.activity.get(source)?.blobSha;
      else {
        AIGitHubService.FileContent file = (AIGitHubService.FileContent) (name ==
          'read_file'
          ? ((Map<String, Object>) result.output).get('file')
          : result.output);
        entry.blobSha = blobId(file?.sha);
      }
    }
    s.activity.put(id, entry);
  }
  private static Map<String, Object> reference(
    String node,
    AIExecutionContext.NodeOutput o,
    Id step
  ) {
    return new Map<String, Object>{
      'node' => node,
      'stepId' => o.stepId ?? step,
      'versionId' => o.versionId,
      'revision' => o.revisionNumber,
      'digest' => o.proposalHash
    };
  }
  public static void artifacts(
    Map<String, Object> trace,
    AIExecutionContext c,
    AINodeResult result
  ) {
    if (c == null)
      return;
    trace.put('runId', c.runId);
    trace.put('stepId', c.claim?.Id);
    trace.put('baseline', baseline(c));
    List<Object> inputs = new List<Object>();
    List<String> keys = new List<String>(c.outputs.keySet());
    keys.sort();
    for (String key : keys) {
      AIExecutionContext.NodeOutput o = c.outputs.get(key);
      if (o.text == null && o.versionId == null)
        continue;
      if (inputs.size() >= 32) {
        trace.put('limited', true);
        break;
      }
      inputs.add(reference(key, o, null));
    }
    if (c.revision?.prior != null)
      inputs.add(reference('Revision source', c.revision.prior, null));
    if (c.fix != null && !c.fix.history.isEmpty()) {
      AIRemediation.Cycle cycle = c.fix.latest();
      trace.put(
        'correction',
        new Map<String, Object>{
          'failedReport' => cycle.failedVersion,
          'analysis' => cycle.analysisVersion,
          'proposal' => cycle.proposalVersion,
          'parent' => cycle.parent,
          'approval' => cycle.approval
        }
      );
    }
    trace.put('inputs', inputs);
    if (result?.status == 'Completed' && result.output != null)
      trace.put(
        'generated',
        reference(c.currentNode, result.output, c.claim?.Id)
      );
  }
  public static String bounded(Map<String, Object> trace) {
    String encoded = JSON.serialize(trace);
    if (encoded.length() <= 32768)
      return encoded;
    trace.put('limited', true);
    trace.put(
      'events',
      new List<String>{ 'Trace limited. Some history was omitted.' }
    );
    encoded = JSON.serialize(trace);
    if (encoded.length() <= 32768)
      return encoded;
    trace.remove('inputs');
    trace.remove('activity');
    return JSON.serialize(trace);
  }
}
