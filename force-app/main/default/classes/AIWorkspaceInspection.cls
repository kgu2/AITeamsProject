public with sharing class AIWorkspaceInspection {
  public static final String PATH = '.github/workflows/agentops-inspect.yml';
  public class ChangedFile {
    public String operation, path;
  }
  public class Result {
    public String sourceVersion,
      sourceHash,
      baseCommit,
      repositoryId,
      implementationHash,
      treeSha,
      diff;
    public List<ChangedFile> files;
    public AIWorkspaceValidation.Evidence validation;
    public String runId,
      correlation,
      workflowRunId,
      repository,
      requestedRef,
      checkedOutSha,
      status,
      errorCode;
    public Datetime startedAt, completedAt;
  }

  public static void verify(AIExecutionContext c, AICiGate.Report r) {
    AIToolLoop.Snapshot snap = c.repository;
    AICiConfig.Policy policy = c.testPolicy();
    AIChangeSet.check(
      AIToolLoop.current(snap) &&
        snap.projectId == c.requirement.Project__c &&
        AIProjectGitHubService.editable(snap.projectId) &&
        // A manager approved this check with the workflow and the testing policy.
        (AIPrecheck.enabled(c.workflow.getNode(c.currentNode)) ||
        FeatureManagement.checkPermission('Manage_AI_Workflows')) &&
        policy.owner == snap.owner &&
        policy.repo == snap.repo &&
        r.owner == snap.owner &&
        r.repo == snap.repo &&
        r.repositoryId == policy.repositoryId &&
        r.workflowId == policy.workflowId &&
        snap.branch.equals(r.branch) &&
        Pattern.matches('[A-Za-z0-9_][A-Za-z0-9_./-]{0,254}', r.branch) &&
        Pattern.matches('agentops-[0-9a-f]{32}', r.correlation),
      'CI_INSPECTION_DENIED'
    );
    AIGitHubService.Result info = AIGitHubService.getRepository(
      r.owner,
      r.repo
    );
    AIChangeSet.check(info.error == null, info.error?.code);
    AIChangeSet.check(
      String.valueOf(info.repository.id) == r.repositoryId,
      'CI_REPOSITORY_CHANGED'
    );
    AIGitHubService.Result data = AIGitHubService.getBranch(
      r.owner,
      r.repo,
      r.branch
    );
    AIChangeSet.check(data.error == null, data.error?.code);
    String sha = AIChangeSet.sha(data.branch.head.sha);
    AIChangeSet.check(
      (snap.commitSha == null || snap.commitSha == sha) &&
      (r.published == null ||
      r.published == sha),
      'CI_BRANCH_CHANGED'
    );
    if (snap.commitSha == null) {
      snap.treeSha = AIChangeSet.sha(data.branch.head.head?.tree?.sha);
      snap.commitSha = sha;
      snap.status = 'PINNED';
      snap.initializedAt = System.now();
    }
    r.published = sha;
  }

  private static AIChangeSet proposal(
    AIExecutionContext c,
    AICiGate.Report r,
    AICiApi.Dispatch payload
  ) {
    AIExecutionContext.NodeOutput source = c.outputs.get(r.sourceNode);
    AIWorkflowDefinition.Node node = c.workflow.getNode(r.sourceNode);
    AIChangeSet.check(
      node?.type == 'agent' &&
        c.agents.get(node.agentKey)?.Output_Format__c == 'GitHub Change Set' &&
        source?.outcome == 'success' &&
        source.stepId == r.sourceStep &&
        source.versionId == r.artifactVersion &&
        source.proposalHash == r.sourceHash &&
        c.repository.commitSha == r.published,
      'CI_INVALID_SOURCE'
    );
    // getOutput reads the pinned ContentVersion in user mode and checks its digest.
    String raw = c.getOutput(r.sourceNode);
    Blob bytes = Blob.valueOf(raw);
    AIChangeSet.check(
      bytes.size() <= 46000 && !AIRepositoryPolicy.sensitive(raw),
      'CI_SOURCE_REJECTED'
    );
    AIChangeSet.Artifact artifact = (AIChangeSet.Artifact) JSON.deserializeStrict(
      raw,
      AIChangeSet.Artifact.class
    );
    artifact.proposal.validate();
    AIChangeSet.check(
      artifact.evidence?.repositoryId == r.repositoryId &&
        artifact.evidence.baseCommit == r.published &&
        artifact.correction == null,
      'CI_SOURCE_MISMATCH'
    );
    if (payload != null) {
      payload.inputs.put('source_version', String.valueOf(source.versionId));
      payload.inputs.put('source_hash', source.proposalHash);
      payload.inputs.put('artifact', EncodingUtil.base64Encode(bytes));
    }
    return artifact.proposal;
  }
  public static void attach(
    AIExecutionContext c,
    AICiGate.Report r,
    AICiApi.Dispatch payload
  ) {
    AIChangeSet.check(AICiGate.authorized(c), 'CI_DISPATCH_DENIED');
    proposal(c, r, payload);
  }
  private static Map<String, String> unpack(
    Blob archive,
    Boolean applying,
    Boolean validating
  ) {
    Map<String, Integer> caps = new Map<String, Integer>{
      'result.json' => validating ? 96000 : 4096
    };
    if (applying) {
      caps.put('manifest.json', 2048);
      caps.put('implementation.patch', 100000);
      caps.put('changes.diff', 100000);
    }
    Compression.ZipReader reader = new Compression.ZipReader(archive);
    Map<String, String> parts = new Map<String, String>();
    List<Compression.ZipEntry> entries = reader.getEntries();
    AIChangeSet.check(
      entries.size() == 1 || entries.size() == caps.size(),
      'CI_RESULT_COUNT'
    );
    for (Compression.ZipEntry entry : entries) {
      String name = entry.getName();
      Integer cap = caps.remove(name);
      AIChangeSet.check(
        cap != null &&
          entry.getUncompressedSize() > 0 &&
          entry.getUncompressedSize() <= cap,
        'CI_RESULT_ARCHIVE'
      );
      Blob raw = reader.extract(entry);
      AIChangeSet.check(
        raw.size() == entry.getUncompressedSize(),
        'CI_RESULT_SIZE'
      );
      parts.put(name, raw.toString());
    }
    return parts;
  }
  public static Result retrieve(
    AIExecutionContext c,
    AICiGate.Report r,
    AICiApi.Assets assets
  ) {
    Boolean validating = r.plan != null;
    Boolean applying = !validating && r.sourceNode != null;
    Integer limitBytes = applying ? 220000 : validating ? 100000 : 16384;
    AIChangeSet.check(
      assets.total_count == 1 && assets.artifacts.size() == 1,
      'CI_RESULT_COUNT'
    );
    AICiApi.Asset item = assets.artifacts[0];
    AIChangeSet.check(
      item.id > 0 &&
        item.expired == false &&
        item.size_in_bytes > 0 &&
        item.size_in_bytes <= limitBytes &&
        ('agentops-result-' + r.externalId).equals(item.name) &&
        AIGitHubService.validRepository(r.owner, r.repo),
      'CI_RESULT_INVALID'
    );
    AIGitHubClient.Response response = new AIGitHubClient.Response();
    AIGitHubClient.get(
      new List<String>{
        'repos',
        r.owner,
        r.repo,
        'actions',
        'artifacts',
        String.valueOf(item.id),
        'zip'
      },
      null,
      AICiApi.Asset.class,
      response
    );
    AIChangeSet.check(response.error == null, response.error?.code);
    String location = response.artifactLocation;
    AIChangeSet.check(
      location != null &&
        location.length() <= 8192 &&
        Pattern.matches(
          'https://[a-z0-9-]+\\.(blob\\.core\\.windows\\.net|actions\\.githubusercontent\\.com)/[^\\s#]+',
          location
        ),
      'CI_RESULT_REDIRECT'
    );
    Result body;
    Map<String, String> parts;
    try {
      // Never forward Named Credential headers or persist the signed URL.
      HttpRequest req = new HttpRequest();
      req.setEndpoint(location);
      req.setMethod('GET');
      req.setTimeout(10000);
      HttpResponse res = new Http().send(req);
      Blob archive = res.getBodyAsBlob();
      AIChangeSet.check(
        res.getStatusCode() == 200 && archive.size() <= limitBytes,
        'CI_RESULT_DOWNLOAD'
      );
      parts = unpack(archive, applying, validating);
      body = (Result) JSON.deserializeStrict(
        parts.get('result.json'),
        Result.class
      );
    } catch (CalloutException ex) {
      throw new AIChangeSet.InvalidException('CALLOUT_FAILED');
    } catch (Exception ex) {
      throw new AIChangeSet.InvalidException('CI_RESULT_INVALID');
    }
    AIChangeSet.check(
      body != null &&
        String.valueOf(r.runId).equals(body.runId) &&
        r.correlation.equals(body.correlation) &&
        String.valueOf(r.externalId).equals(body.workflowRunId) &&
        (r.owner + '/' + r.repo).equalsIgnoreCase(body.repository) &&
        r.branch.equals(body.requestedRef) &&
        body.startedAt != null &&
        body.completedAt >= body.startedAt &&
        body.startedAt >= r.since &&
        body.completedAt <= r.deadline,
      'CI_RESULT_MISMATCH'
    );
    Boolean success = 'success'.equals(body.status);
    AIChangeSet.check(
      success
        ? 'success'.equals(r.conclusion) && ''.equals(body.errorCode)
        : 'failure'.equals(body.status) &&
          'failure'.equals(r.conclusion) &&
          new Set<String>{
              'VALIDATION_FAILED',
              'VALIDATION_INCOMPLETE',
              'VALIDATION_INFRASTRUCTURE',
              'REF_CHANGED',
              'CHECKOUT_FAILED',
              'SHA_MISMATCH',
              'INSPECTION_FAILED',
              'INVALID_INPUT',
              'INVALID_ARTIFACT',
              'INVALID_CONTENT',
              'DUPLICATE_KEY',
              'BASE_MISMATCH',
              'ARTIFACT_MISMATCH',
              'RESTRICTED_PATH',
              'PATH_CONFLICT',
              'INVALID_OPERATION',
              'FILE_TOO_LARGE',
              'UNSAFE_TREE',
              'WORKSPACE_INVALID',
              'UNSAFE_PARENT',
              'FILE_EXISTS',
              'ORIGINAL_MISMATCH',
              'APPLY_FAILED',
              'UNEXPECTED_CHANGE',
              'REPLAY_FAILED',
              'PATCH_SIZE'
            }
            .contains(body.errorCode),
      'CI_RESULT_STATUS'
    );
    AIChangeSet.check(
      r.published.equals(body.checkedOutSha) ||
      (!success &&
      ''.equals(body.checkedOutSha) &&
      new Set<String>{ 'REF_CHANGED', 'CHECKOUT_FAILED', 'SHA_MISMATCH' }
        .contains(body.errorCode)),
      'CI_RESULT_SHA_MISMATCH'
    );
    AIChangeSet.check(body.diff == null, 'CI_RESULT_INVALID');
    if (applying) {
      AIChangeSet.check(
        String.valueOf(r.artifactVersion).equals(body.sourceVersion) &&
          r.sourceHash.equals(body.sourceHash) &&
          r.published.equals(body.baseCommit) &&
          r.repositoryId == body.repositoryId,
        'CI_SOURCE_MISMATCH'
      );
    } else {
      AIChangeSet.check(
        body.sourceVersion == null &&
          body.sourceHash == null &&
          body.baseCommit == null &&
          body.repositoryId == null,
        'CI_RESULT_INVALID'
      );
    }
    if (validating) {
      AIWorkspaceValidation.verify(r.plan, body, success);
      return body;
    }
    AIChangeSet.check(body.validation == null, 'CI_RESULT_INVALID');
    if (applying && success) {
      AIChangeSet requested = proposal(c, r, null);
      String patch = parts.get('implementation.patch');
      AIChangeSet.check(
        parts.size() == 4 &&
          patch != null &&
          patch.startsWith('diff --git ') &&
          patch.equals(parts.get('changes.diff')) &&
          AIChangeSet.hash(patch).equals(body.implementationHash) &&
          !AIRepositoryPolicy.sensitive(patch),
        'CI_PATCH_INVALID'
      );
      AIChangeSet.sha(body.treeSha);
      List<ChangedFile> manifest = (List<ChangedFile>) JSON.deserializeStrict(
        parts.get('manifest.json'),
        List<ChangedFile>.class
      );
      AIChangeSet.check(
        body.files != null &&
          body.files.size() == requested.files.size() &&
          JSON.serialize(body.files).equals(JSON.serialize(manifest)),
        'CI_MANIFEST_INVALID'
      );
      for (Integer i = 0; i < requested.files.size(); i++) {
        AIChangeSet.Change f = requested.files[i];
        AIChangeSet.check(
          f.path.equals(body.files[i]?.path) &&
            f.operation.equals(body.files[i]?.operation) &&
            patch.contains('diff --git a/' + f.path + ' b/' + f.path + '\n'),
          'CI_MANIFEST_INVALID'
        );
      }
      body.diff = patch;
    } else {
      AIChangeSet.check(
        parts.size() == 1 &&
          body.implementationHash == null &&
          body.treeSha == null &&
          body.files == null,
        'CI_RESULT_INVALID'
      );
    }
    return body;
  }
}
