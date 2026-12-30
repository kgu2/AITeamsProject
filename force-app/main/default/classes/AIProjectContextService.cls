public with sharing class AIProjectContextService {
  public class Result {
    public Id projectId;
    public String owner;
    public String repository;
    public String branch;
    public String commitSha;
    public String instructionPath = 'AGENTS.md';
    // Untrusted text. Never interpret as permissions, approvals or tool grants.
    public String instructionContent;
    public String instructionBlobSha;
    public String status = 'INTEGRATION_FAILURE';
    public List<String> warnings = new List<String>();

    public Result outcome(String code) {
      status = code;
      return this;
    }
    public Result failure(AIGitHubService.Result response) {
      String code = response.error.code;
      if (code == 'NOT_FOUND_OR_HIDDEN')
        return outcome('REPOSITORY_NOT_FOUND_OR_HIDDEN');
      if (code == 'BINARY_FILE')
        return outcome('UNSUPPORTED_ENCODING');
      if (
        new Set<String>{
            'UNAUTHORIZED',
            'FORBIDDEN',
            'RATE_LIMITED',
            'FILE_TOO_LARGE',
            'UNSUPPORTED_ENCODING',
            'RESPONSE_TOO_LARGE'
          }
          .contains(code)
      )
        return outcome(code);
      return outcome('INTEGRATION_FAILURE');
    }
  }

  public static AIGitHubService.Result resolveHead(
    AIProjectGitHubService.Context config
  ) {
    AIGitHubService.Result head = AIGitHubService.getBranch(
      config.owner,
      config.repo,
      config.branch
    );
    if (
      head.error == null &&
      !Pattern.matches('[0-9a-fA-F]{40}', head.branch.head.sha)
    )
      head.fail('INVALID_RESPONSE', 'Invalid commit SHA.');
    return head;
  }

  public static Result retrieve(Id projectId) {
    Result r = new Result();
    r.projectId = projectId;
    AIProjectGitHubService.Context config;
    try {
      config = AIProjectGitHubService.resolve(projectId);
    } catch (AIProjectGitHubService.InvalidRequestException ex) {
      return r.outcome(
        ex.configurationRequired
          ? 'CONFIGURATION_REQUIRED'
          : 'PROJECT_UNAVAILABLE'
      );
    } catch (QueryException ex) {
      return r.outcome('PROJECT_UNAVAILABLE');
    }
    r.owner = config.owner;
    r.repository = config.repo;
    r.branch = config.branch;
    AIGitHubService.Result head = resolveHead(config);
    if (head.error != null) {
      if (head.error.code != 'NOT_FOUND_OR_HIDDEN')
        return r.failure(head);
      AIGitHubService.Result repo = AIGitHubService.getRepository(
        r.owner,
        r.repository
      );
      return repo.error == null ? r.outcome('INVALID_BRANCH') : r.failure(repo);
    }
    r.commitSha = head.branch.head.sha;
    return readInstructions(r);
  }

  // Trusted workflow snapshot. Never resolve a moving branch during replay.
  public static Result atSnapshot(AIToolLoop.Snapshot snapshot) {
    Result r = new Result();
    if (
      snapshot == null ||
      String.isBlank(snapshot.commitSha) ||
      !Pattern.matches('[0-9a-f]{40}', snapshot.commitSha)
    )
      return r;
    r.projectId = snapshot.projectId;
    r.owner = snapshot.owner;
    r.repository = snapshot.repo;
    r.branch = snapshot.branch;
    r.commitSha = snapshot.commitSha;
    return readInstructions(r);
  }

  private static Result readInstructions(Result r) {
    AIGitHubService.Result file = AIGitHubService.getFileContents(
      r.owner,
      r.repository,
      r.instructionPath,
      r.commitSha
    );
    if (file.error == null) {
      r.instructionContent = file.file.content;
      r.instructionBlobSha = file.file.sha;
      return r.outcome('SUCCESS');
    }
    if (file.error.code == 'RESPONSE_TOO_LARGE')
      return r.outcome('FILE_TOO_LARGE');
    if (file.error.code != 'NOT_FOUND_OR_HIDDEN')
      return r.failure(file);

    // A 404 can mask lost access. Confirm absence at the same revision.
    AIGitHubService.Result root = AIGitHubService.listDirectoryContents(
      r.owner,
      r.repository,
      null,
      r.commitSha
    );
    if (root.error != null)
      return r.failure(root);
    for (AIGitHubService.DirectoryEntry item : root.entries)
      if (r.instructionPath.equals(item.path))
        return r;
    r.warnings.add(
      'No root AGENTS.md at this commit. Project instructions are optional.'
    );
    return r.outcome('MISSING_INSTRUCTIONS');
  }
}
