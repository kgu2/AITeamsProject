public with sharing class AIWorkspaceInspection {
  public static final String PATH = '.github/workflows/agentops-inspect.yml';
  public class Result {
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
    AIChangeSet.check(
      AIToolLoop.current(snap) &&
        snap.projectId == c.requirement.Project__c &&
        AIProjectGitHubService.editable(snap.projectId) &&
        FeatureManagement.checkPermission('Manage_AI_Workflows') &&
        c.ciPolicy.owner == snap.owner &&
        c.ciPolicy.repo == snap.repo &&
        r.owner == snap.owner &&
        r.repo == snap.repo &&
        r.repositoryId == c.ciPolicy.repositoryId &&
        r.workflowId == c.ciPolicy.workflowId &&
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

  public static Result retrieve(AICiGate.Report r, AICiApi.Assets assets) {
    AIChangeSet.check(
      assets.total_count == 1 && assets.artifacts.size() == 1,
      'CI_RESULT_COUNT'
    );
    AICiApi.Asset item = assets.artifacts[0];
    AIChangeSet.check(
      item.id > 0 &&
        item.expired == false &&
        item.size_in_bytes > 0 &&
        item.size_in_bytes <= 16384 &&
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
    try {
      // Never forward Named Credential headers or persist the signed URL.
      HttpRequest req = new HttpRequest();
      req.setEndpoint(location);
      req.setMethod('GET');
      req.setTimeout(10000);
      HttpResponse res = new Http().send(req);
      Blob archive = res.getBodyAsBlob();
      AIChangeSet.check(
        res.getStatusCode() == 200 && archive.size() <= 16384,
        'CI_RESULT_DOWNLOAD'
      );
      Compression.ZipReader reader = new Compression.ZipReader(archive);
      List<Compression.ZipEntry> entries = reader.getEntries();
      AIChangeSet.check(
        entries.size() == 1 &&
          'result.json'.equals(entries[0].getName()) &&
          entries[0].getUncompressedSize() <= 4096,
        'CI_RESULT_ARCHIVE'
      );
      Blob raw = reader.extract(entries[0]);
      AIChangeSet.check(raw.size() <= 4096, 'CI_RESULT_SIZE');
      body = (Result) JSON.deserializeStrict(raw.toString(), Result.class);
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
              'REF_CHANGED',
              'CHECKOUT_FAILED',
              'SHA_MISMATCH',
              'INSPECTION_FAILED'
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
    return body;
  }
}
