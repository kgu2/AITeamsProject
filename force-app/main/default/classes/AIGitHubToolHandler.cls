public with sharing class AIGitHubToolHandler implements AIToolHandler {
  private static final Map<String, String> keys = new Map<String, String>{
    'github_get_repository' => '',
    'github_list_branches' => '',
    'github_get_branch' => 'branch',
    'github_list_directory' => 'path',
    'github_read_file' => 'path',
    'github_get_repository_tree' => 'recursive'
  };
  // Fail closed on schema drift, including new properties and relaxed requirements.
  public Boolean supports(AIToolTypes.Definition d) {
    if (!keys.containsKey(d.name) || !d.requiresProject)
      return false;
    String key = keys.get(d.name);
    Map<String, Object> schema = d.parameters;
    Map<String, Object> props = (Map<String, Object>) schema.get('properties');
    List<Object> required = (List<Object>) schema.get('required');
    if (
      schema.size() != 4 ||
      !'object'.equals((String) schema.get('type')) ||
      (Boolean) schema.get('additionalProperties') != false ||
      props == null ||
      required.size() != (d.name == 'github_read_file' ? 1 : 0) ||
      (!required.isEmpty() && !'path'.equals((String) required[0]))
    )
      return false;
    if (key == '')
      return props.isEmpty();
    Map<String, Object> spec = (Map<String, Object>) props.get(key);
    String kind = key == 'recursive' ? 'boolean' : 'string';
    return props.size() == 1 &&
      spec.size() == 1 &&
      kind.equals((String) spec.get('type'));
  }
  private static AIToolTypes.Result failed(AIGitHubService.Result data) {
    String code = data.error.code;
    AIToolTypes.Result r = new AIToolTypes.Result();
    r.retryable = new Set<String>{
        'RATE_LIMITED',
        'SERVER_ERROR',
        'TIMEOUT',
        'CALLOUT_FAILED'
      }
      .contains(code);
    r.truncated = new Set<String>{
        'TRUNCATED_TREE',
        'ENTRY_LIMIT',
        'RESPONSE_TOO_LARGE',
        'FILE_TOO_LARGE'
      }
      .contains(code);
    return r.fail(code, data.error.message);
  }
  private Integer remainingChars = 15000;
  private void append(AIToolTypes.Result r, List<Object> items, Object item) {
    remainingChars -= JSON.serialize(item).length() + 1;
    if (items.size() >= 300 || remainingChars < 0)
      r.truncated = true;
    else
      items.add(item);
  }
  private static Boolean validPath(String path, Boolean file) {
    if (!file && (path == null || path == '' || path == '/'))
      return true;
    if (
      String.isBlank(path) ||
      path.startsWith('/') ||
      path.endsWith('/') ||
      path.contains('//') ||
      path.contains('\\') ||
      path.contains(':') ||
      path.contains('%') ||
      Pattern.compile('[\\x00-\\x1f\\x7f]').matcher(path).find()
    )
      return false;
    for (String part : path.split('/'))
      if (part == '.' || part == '..' || String.isBlank(part))
        return false;
    return true;
  }
  public AIToolTypes.Result run(AIToolExecutor.Invocation invocation) {
    AIToolTypes.Result result = new AIToolTypes.Result();
    AIProjectGitHubService.Context c;
    try {
      c = AIProjectGitHubService.resolve(invocation.projectId);
    } catch (AIProjectGitHubService.InvalidRequestException e) {
      return result.fail(
        'PROJECT_UNAVAILABLE',
        'Use an accessible, enabled and verified project.'
      );
    }
    String name = invocation.name;
    if (
      invocation.projectRevision != null &&
      !invocation.projectRevision.equals(c.revision)
    )
      return result.fail(
        'PROJECT_CHANGED',
        'Project changed during execution.'
      );
    String ref = invocation.commitSha ?? c.branch;
    Map<String, Object> args = invocation.args;
    String path = (String) args.get('path');
    List<Object> items = new List<Object>();
    AIGitHubService.Result data;
    switch on name {
      when 'github_get_repository' {
        data = AIGitHubService.getRepository(c.owner, c.repo);
        result.output = data.repository;
      }
      when 'github_list_branches' {
        data = AIGitHubService.listBranches(c.owner, c.repo, 1, 100, 3);
        if (data.error == null) {
          for (AIGitHubService.Branch b : data.branches) {
            append(result, items, b.name);
            if (result.truncated)
              break;
          }
          result.truncated = result.truncated || data.nextPage != null;
          result.output = items;
        }
      }
      when 'github_get_branch', 'github_get_repository_tree' {
        if (
          args.containsKey('branch') &&
          !c.branch.equals((String) args.get('branch'))
        )
          return result.fail(
            'BRANCH_DENIED',
            'Only the configured target branch is authorized.'
          );
        if (invocation.commitSha != null) {
          if (name == 'github_get_branch') {
            result.success = true;
            result.output = new Map<String, Object>{
              'name' => c.branch,
              'sha' => ref
            };
            return result;
          }
          data = new AIGitHubService.Result();
        } else
          data = AIGitHubService.getBranch(c.owner, c.repo, c.branch);
        if (data.error != null)
          return failed(data);
        if (name == 'github_get_branch')
          result.output = data.branch;
        else {
          String sha = invocation.treeSha ?? data.branch?.head?.head?.tree?.sha;
          if (String.isBlank(sha) || !Pattern.matches('[0-9a-f]{40}', sha))
            return result.fail('INVALID_RESPONSE', 'Missing GitHub tree SHA.');
          data = AIGitHubService.getRepositoryTree(
            c.owner,
            c.repo,
            sha,
            args.get('recursive') == true
          );
          if (data.error == null) {
            if (data.tree.sha != sha)
              return result.fail('INVALID_RESPONSE', 'Tree SHA mismatch.');
            for (AIGitHubService.TreeEntry entry : data.tree.tree) {
              if (invocation.commitSha == null)
                append(result, items, entry);
              else
                append(
                  result,
                  items,
                  new Map<String, String>{
                    'path' => entry.path,
                    'type' => entry.type
                  }
                );
              if (result.truncated)
                break;
            }
            result.output = new Map<String, Object>{
              'sha' => sha,
              'entries' => items
            };
          }
        }
      }
      when 'github_list_directory', 'github_read_file' {
        Boolean file = name == 'github_read_file';
        if (!validPath(path, file))
          return result.fail(
            'INVALID_ARGUMENTS',
            'Use a relative repository path.'
          );
        if (file) {
          if (AIRepositoryPolicy.blocked(path))
            return result.fail(
              'SENSITIVE_FILE',
              'Credential files are restricted.'
            );
          data = AIGitHubService.getFileContents(c.owner, c.repo, path, ref);
          if (data.error == null) {
            String text = data.file.content;
            if (AIRepositoryPolicy.sensitive(text))
              return result.fail(
                'SENSITIVE_OUTPUT',
                'Possible credentials detected. Output withheld.'
              );
            result.truncated = text.length() > 8000;
            data.file.content = text.left(8000);
            result.output = data.file;
          }
        } else {
          data = AIGitHubService.listDirectoryContents(
            c.owner,
            c.repo,
            path,
            ref
          );
          if (data.error == null) {
            for (AIGitHubService.DirectoryEntry entry : data.entries) {
              if (invocation.commitSha == null)
                append(result, items, entry);
              else
                append(
                  result,
                  items,
                  new Map<String, String>{
                    'path' => entry.path,
                    'type' => entry.type
                  }
                );
              if (result.truncated)
                break;
            }
            result.output = items;
          }
        }
      }
      when else {
        return result.fail('UNSUPPORTED_TOOL', 'Unsupported GitHub operation.');
      }
    }
    if (data.error != null)
      return failed(data);
    result.success = true;
    return result;
  }
}
