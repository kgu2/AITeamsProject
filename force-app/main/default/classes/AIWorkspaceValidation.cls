public with sharing class AIWorkspaceValidation {
  public class Plan {
    public Id versionId, stepId;
    public String implementationHash, treeSha, repositoryId, baseCommit;
    public List<String> operations;
  }
  public class Operation {
    public String operation, status, stdout, stderr, junit;
    public Integer exitCode, durationMs;
    public Boolean truncated;
  }
  public class Evidence {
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
  // The checks that the workflow asks for, in order.
  public static List<String> selected(String policy) {
    AIChangeSet.check(
      String.isNotBlank(policy) &&
        policy.length() <= 96 &&
        !policy.endsWith(','),
      'VALIDATION_POLICY'
    );
    List<String> chosen = new List<String>();
    for (String key : policy.split(',')) {
      AIChangeSet.check(
        supported.contains(key) &&
          !chosen.contains(key) &&
          (key != 'install' || chosen.isEmpty()),
        'VALIDATION_POLICY'
      );
      chosen.add(key);
    }
    return chosen;
  }
  public static List<String> planned(AIExecutionContext c) {
    return selected(
      (String) c.workflow.getNode(c.currentNode).config.get('validation')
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
    plan.versionId = AIExecutionContext.saveVersion(
      c.runId,
      r.implementationPatch,
      'Verified implementation',
      'implementation.patch'
    );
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
        plan.operations == planned(c),
      'VALIDATION_DENIED'
    );
    Blob raw = patch(plan);
    AIChangeSet.check(raw.size() <= 46000, 'VALIDATION_PATCH_SIZE');
    String serialized = JSON.serialize(
      new Map<String, Object>{
        'plan' => plan,
        'patch' => EncodingUtil.base64Encode(raw)
      }
    );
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
  }
}
