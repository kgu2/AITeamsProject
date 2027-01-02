public with sharing class AIExecutionContext {
  public class ExecutionException extends Exception {
  }
  // Bound matcher work even on File-sized text. Keep more than the longest
  // normalized credential signature across windows, including long separators.
  public static Boolean matchesSensitive(
    String value,
    Pattern rule,
    Boolean quoted
  ) {
    String carry = '';
    for (
      Integer positionIdx = 0; positionIdx < value.length(); positionIdx += 8192
    ) {
      String part =
        carry +
        value.substring(
          positionIdx,
          Math.min(positionIdx + 8192, value.length())
        );
      part = part.replaceAll(quoted ? '["\\s]+' : '\\s+', ' ');
      if (rule.matcher(part).find())
        return true;
      carry = part.right(96);
    }
    return false;
  }
  // Credentials belong in Named Credentials. Reject common inline secret formats.
  public static Boolean containsSecret(String data) {
    if (String.isBlank(data))
      return false;
    String value = data.toLowerCase().replace('"', '').replace('\\', '');
    return value.contains('bearer ') ||
      value.contains('sk-proj-') ||
      value.contains('-----begin private key') ||
      matchesSensitive(
        value,
        Pattern.compile(
          '(?:api[_-]?key|access_token|client_secret|password)\\s*[:=]\\s*[^,}\\s]'
        ),
        false
      );
  }
  public Id runId;
  public AIRemediation.State fix;
  public AICiConfig.Policy ciPolicy;
  public AIPrecheck.State precheck;
  public AICiGate.Report ci;
  public AIDebugCycle.State debugging;
  public AIQualityGate.State qa;
  public AIFeedback.State feedback;
  public transient String developerResponse;
  public Integer gitRecoveries;
  public String pullNonce;
  public Boolean reconcileOnly;
  // Files that agents of this run already read. See AISharedFiles.
  public Id sharedFiles;
  // The saved state before the step that failed. See AIRunContinuation.
  public Id resumePoint;
  public AIToolLoop.Snapshot repository;
  public AIToolLoop.State conversation;
  public transient AI_Step_Run__c claim;
  public transient String externalReceipt;
  public AI_Requirement__c requirement;
  public transient AIWorkflowDefinition workflow;
  public transient Map<String, AI_Agent__c> agents;
  public String currentNode;
  public Integer sequence = 0, maxSteps, maxRetries, maxTokens;
  public Integer inputTokens = 0, outputTokens = 0, totalTokens = 0;
  public Map<String, String> metadata = new Map<String, String>();
  public Map<String, NodeOutput> outputs = new Map<String, NodeOutput>();
  // While revising, keep the replaced output out of authoritative downstream inputs.
  public Revision revision;
  public class Revision {
    public String gateId, targetId, feedback;
    public Id approvalId;
    public Integer ordinal;
    public NodeOutput prior;
  }
  public class NodeOutput {
    public Map<String, Id> reviewed;
    public Id stepId;
    public Integer revisionNumber;
    public String text;
    public String outcome;
    public String proposalHash;
    public Id versionId;
    // Feedback runs only. File digest and the exact upstream results consumed.
    public String digest, basis;
  }
  // Checks before and after publication use different GitHub workflows.
  public AICiConfig.Policy testPolicy() {
    return currentNode != null &&
      AIPrecheck.enabled(workflow.getNode(currentNode))
      ? precheck?.policy
      : ciPolicy;
  }
  public Map<String, Id> proposalInputs() {
    Map<String, Id> versions = new Map<String, Id>();
    for (String key : outputs.keySet()) {
      NodeOutput o = outputs.get(key);
      if (
        o.proposalHash != null &&
        o.versionId != null &&
        o.outcome == 'success' &&
        workflow.getNode(key)?.type == 'agent'
      )
        versions.put(key, o.versionId);
    }
    return versions.isEmpty() ? null : versions;
  }
  public void addOutput(String key, NodeOutput value) {
    if (outputs.containsKey(key))
      throw new ExecutionException('Repeated node.');
    outputs.put(key, value);
  }
  public String getOutput(String key) {
    NodeOutput result = outputs.get(key);
    if (result?.versionId == null)
      return result?.text;
    String data = readVersion(result.versionId);
    String expected = result.proposalHash ?? result.digest;
    if (expected != null && !expected.equals(AIChangeSet.hash(data)))
      throw new ExecutionException('Artifact hash mismatch.');
    return data;
  }
  public String previousDeliverable() {
    return revision.prior.versionId == null
      ? revision.prior.text
      : readVersion(revision.prior.versionId);
  }
  public String encode() {
    return JSON.serialize(this);
  }
  public static AIExecutionContext decode(String source) {
    return (AIExecutionContext) JSON.deserialize(
      source,
      AIExecutionContext.class
    );
  }
  // Working copies of run state. AIFileCleanup may remove superseded ones.
  public static final String STATE_TITLE = 'Run state';
  public static Id saveVersion(Id parent, String content) {
    return saveVersion(parent, content, 'Workflow artifact', 'workflow.txt');
  }
  public static Id saveVersion(
    Id parent,
    String content,
    String title,
    String filename
  ) {
    if (content.length() > 500000)
      throw new ExecutionException('Artifact exceeds safe processing size.');
    ContentVersion file = new ContentVersion(
      Title = title,
      PathOnClient = filename,
      FirstPublishLocationId = parent,
      VersionData = Blob.valueOf(content)
    );
    insert as user file;
    return file.Id;
  }
  private static String readVersion(Id versionId) {
    ContentVersion file = [
      SELECT VersionData
      FROM ContentVersion
      WHERE Id = :versionId
      WITH USER_MODE
    ];
    return file.VersionData.toString();
  }
  public static String store(Id parent, String source) {
    if (source == null || source.length() <= 120000)
      return source;
    return pointer(saveVersion(parent, source, STATE_TITLE, 'run-state.txt'));
  }
  public static String pointer(Id version) {
    return JSON.serialize(new Map<String, Id>{ 'contentVersionId' => version });
  }
  // The File that holds this value, or null if the value itself is here.
  public static String fileOf(String source) {
    return source != null && source.startsWith('{"contentVersionId":')
      ? (String) ((Map<String, Object>) JSON.deserializeUntyped(source))
          .get('contentVersionId')
      : null;
  }
  public static String restore(String source) {
    String file = fileOf(source);
    return file == null ? source : readVersion((Id) file);
  }
  public static AIExecutionContext load(AI_Run__c row) {
    AIExecutionContext c = decode(restore(row.Context_JSON__c));
    c.workflow = AIWorkflowParser.parse(row.Workflow_Snapshot__c);
    c.agents = (Map<String, AI_Agent__c>) JSON.deserialize(
      restore(row.Agent_Config_Snapshot__c),
      Map<String, AI_Agent__c>.class
    );
    return c;
  }
}
