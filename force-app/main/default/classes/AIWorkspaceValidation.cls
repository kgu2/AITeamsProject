public with sharing class AIWorkspaceValidation {
  public class Plan {
    public Id versionId, applicationReport, stepId;
    public Id testVersion, planVersion;
    public String testHash, planHash;
    public String implementationHash, treeSha, repositoryId, baseCommit;
    public List<String> operations;
  }
  public class Operation {
    public String operation, status, stdout, stderr, junit;
    public Integer exitCode, durationMs;
    public Boolean truncated;
  }
  public class Evidence {
    public String testVersion, testHash, planVersion, planHash;
    public String versionId,
      implementationHash,
      treeSha,
      stepId,
      baseCommit,
      repositoryId;
    public List<Operation> operations;
  }
  private static final Set<String> supported = new Set<String>{
    'install',
    'build',
    'unit',
    'lint',
    'analyze',
    'syntax',
    'apex',
    'org'
  };
  // A manager chooses required operations and optionally permits ?name requests.
  public static List<String> selected(
    String policy,
    Map<String, String> metadata
  ) {
    AIChangeSet.check(
      String.isNotBlank(policy) &&
        policy.length() <= 96 &&
        !policy.endsWith(','),
      'VALIDATION_POLICY'
    );
    Set<String> seen = new Set<String>();
    List<String> chosen = new List<String>();
    Boolean required = false;
    for (String item : policy.split(',')) {
      Boolean optional = item.startsWith('?');
      String key = optional ? item.substring(1) : item;
      AIChangeSet.check(
        supported.contains(key) &&
          seen.add(key) &&
          (key != 'install' ||
          seen.size() == 1),
        'VALIDATION_POLICY'
      );
      if (!optional)
        required = true;
      if (!optional || metadata.get('validation.' + key) == 'requested')
        chosen.add(key);
    }
    AIChangeSet.check(required, 'VALIDATION_POLICY');
    return chosen;
  }
  public static AIToolTypes.Result request(AIExecutionContext c, String key) {
    AIToolTypes.Result response = new AIToolTypes.Result();
    if (supported.contains(key) && c != null) {
      if (
        c.ci?.execution?.validation != null &&
        (c.qa == null ||
        c.currentNode != c.qa.planner)
      ) {
        for (Operation op : c.ci.execution.validation.operations)
          if (op.operation.equals(key)) {
            response.success = true;
            response.output = op;
            return response;
          }
      }
      for (AIWorkflowDefinition.Node n : c.workflow.nodes) {
        if (
          n.type != 'runAutomatedTests' ||
          n.config.get('inspect') != true ||
          (n.config.get('changeSetSourceNodeId') != c.currentNode &&
          n.config.get('qaSourceNodeId') != c.currentNode) ||
          !(n.config.get('validation') instanceof String)
        )
          continue;
        List<String> approved = ((String) n.config.get('validation'))
          .split(',');
        if (approved.contains(key) || approved.contains('?' + key)) {
          c.metadata.put('validation.' + key, 'requested');
          response.success = true;
          response.output = new Map<String, String>{
            'operation' => key,
            'status' => 'requested',
            'message' => c.qa != null &&
              c.currentNode == c.qa.planner
              ? 'Pending independent QA execution.'
              : 'Pending verified application. No command has run.'
          };
          return response;
        }
      }
    }
    return response.fail(
      'VALIDATION_DENIED',
      'No approved operation for this step.'
    );
  }
  public static void checkpoint(AIExecutionContext c, AINodeResult r) {
    Plan plan = c.ci.plan;
    AIChangeSet.check(
      plan.versionId == null &&
        r.implementationPatch != null &&
        AIChangeSet.hash(r.implementationPatch).equals(plan.implementationHash),
      'VALIDATION_PATCH'
    );
    plan.applicationReport = AIExecutionContext.saveVersion(
      c.runId,
      r.output.text
    );
    plan.versionId = AIExecutionContext.saveVersion(
      c.runId,
      r.implementationPatch,
      c.debugging == null
        ? 'Verified implementation'
        : 'Implementation candidate ' + c.debugging.latest().ordinal,
      'implementation.patch'
    );
    if (c.debugging != null) {
      AIDebugCycle.Attempt candidate = c.debugging.latest();
      candidate.applicationId = plan.applicationReport;
      candidate.applicationHash = AIChangeSet.hash(r.output.text);
      candidate.patchId = plan.versionId;
      candidate.patchHash = plan.implementationHash;
      candidate.status = 'Validating';
      candidate.correlation = c.ci.correlation;
      c.debugging.candidateVersion = plan.versionId;
    }
    c.metadata.put('implementationVersionId', String.valueOf(plan.versionId));
  }
  private static Blob patch(Plan plan) {
    ContentVersion file = [
      SELECT VersionData
      FROM ContentVersion
      WHERE Id = :plan.versionId
      WITH USER_MODE
    ];
    AIChangeSet.check(
      AIChangeSet.hash(file.VersionData.toString())
        .equals(plan.implementationHash),
      'VALIDATION_PATCH'
    );
    return file.VersionData;
  }
  public static void attach(AIExecutionContext c, AICiApi.Dispatch payload) {
    Plan plan = c.ci.plan;
    AIChangeSet.check(
      AICiGate.authorized(c) &&
        plan.versionId != null &&
        plan.stepId == c.claim.Id &&
        plan.baseCommit == c.repository.commitSha &&
        plan.repositoryId == c.ci.repositoryId &&
        plan.operations == AIQualityGate.operations(c, plan),
      'VALIDATION_DENIED'
    );
    Blob raw = patch(plan);
    AIChangeSet.check(raw.size() <= 46000, 'VALIDATION_PATCH_SIZE');
    Map<String, Object> bundle = new Map<String, Object>{
      'plan' => plan,
      'patch' => EncodingUtil.base64Encode(raw)
    };
    if (plan.testVersion != null)
      bundle.put(
        'tests',
        EncodingUtil.base64Encode(
          Blob.valueOf(AIDebugCycle.read(plan.testVersion, plan.testHash))
        )
      );
    String serialized = JSON.serialize(bundle);
    AIChangeSet.check(serialized.length() <= 64500, 'VALIDATION_PATCH_SIZE');
    payload.inputs.put('validation', serialized);
  }
  public static void verify(
    Plan plan,
    AIWorkspaceInspection.Result body,
    Boolean success
  ) {
    Evidence e = body.validation;
    AIChangeSet.check(
      e != null &&
        String.valueOf(plan.versionId).equals(e.versionId) &&
        String.valueOf(plan.stepId).equals(e.stepId) &&
        plan.implementationHash.equals(e.implementationHash) &&
        plan.treeSha.equals(e.treeSha) &&
        plan.baseCommit.equals(e.baseCommit) &&
        plan.repositoryId.equals(e.repositoryId) &&
        (plan.testVersion == null
          ? e.testVersion == null &&
            e.testHash == null &&
            e.planVersion == null &&
            e.planHash == null
          : String.valueOf(plan.testVersion).equals(e.testVersion) &&
            plan.testHash.equals(e.testHash) &&
            String.valueOf(plan.planVersion).equals(e.planVersion) &&
            plan.planHash.equals(e.planHash)) &&
        e.operations != null &&
        plan.operations.size() == e.operations.size() &&
        body.files == null &&
        body.implementationHash == null &&
        body.treeSha == null &&
        !AIRepositoryPolicy.sensitive(JSON.serialize(e)),
      'VALIDATION_MISMATCH'
    );
    Boolean failed = false, infra = false, incomplete = false;
    for (Integer i = 0; i < plan.operations.size(); i++) {
      Operation op = e.operations[i];
      AIChangeSet.check(
        plan.operations[i].equals(op?.operation) &&
          op.durationMs >= 0 &&
          op.durationMs <= 600000 &&
          op.truncated != null &&
          op.stdout != null &&
          op.stderr != null &&
          op.stdout.length() <= 1200 &&
          op.stderr.length() <= 1200 &&
          (op.junit == null ||
          (op.operation == 'unit' &&
          op.junit.length() <= 4096)),
        'VALIDATION_OPERATION'
      );
      if ('passed'.equals(op.status) || 'failed'.equals(op.status)) {
        AIChangeSet.check(
          op.exitCode >= 0 &&
            op.exitCode <= 255 &&
            (op.exitCode == 0) == 'passed'.equals(op.status) &&
            op.operation != 'apex' &&
            op.operation != 'org',
          'VALIDATION_EXIT'
        );
        if (op.exitCode != 0)
          failed = true;
      } else {
        AIChangeSet.check(
          new Set<String>{
              'timeout',
              'unsupported',
              'skipped',
              'infrastructure'
            }
            .contains(op.status) && op.exitCode == null,
          'VALIDATION_STATUS'
        );
        if (op.status == 'infrastructure')
          infra = true;
        else if (op.status == 'timeout')
          failed = true;
        else
          incomplete = true;
      }
    }
    String expected = infra
      ? 'VALIDATION_INFRASTRUCTURE'
      : failed
          ? 'VALIDATION_FAILED'
          : incomplete ? 'VALIDATION_INCOMPLETE' : '';
    AIChangeSet.check(
      expected.equals(body.errorCode) && success == (expected == ''),
      'VALIDATION_STATUS'
    );
    body.diff = patch(plan).toString();
  }
}
