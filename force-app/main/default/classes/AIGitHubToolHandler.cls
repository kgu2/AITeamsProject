public with sharing class AIGitHubToolHandler implements AIToolHandler {
  private static final Map<String, String> keys = new Map<String, String>{
    'request_validation' => 'operation',
    'list_files' => 'path',
    'read_file' => 'path',
    'search_code' => 'query',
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
    Boolean search = d.name == 'search_code';
    Boolean mandatory =
      search ||
      d.name == 'request_validation' ||
      d.name == 'read_file' ||
      d.name == 'github_read_file';
    if (
      schema.size() != 4 ||
      !'object'.equals((String) schema.get('type')) ||
      (Boolean) schema.get('additionalProperties') != false ||
      props == null ||
      required.size() != (mandatory ? 1 : 0) ||
      (mandatory && !key.equals((String) required[0]))
    )
      return false;
    if (key == '')
      return props.isEmpty();
    Map<String, Object> spec = (Map<String, Object>) props.get(key);
    String kind = key == 'recursive' ? 'boolean' : 'string';
    if (search) {
      Map<String, Object> scope = (Map<String, Object>) props.get('path');
      if (
        scope == null ||
        scope.size() != 1 ||
        !'string'.equals((String) scope.get('type'))
      )
        return false;
    }
    return props.size() == (search ? 2 : 1) &&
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
  // Matches the largest file a change set may contain.
  public static final Integer FILE_CHARS = 20000;
  // read_file wraps the file with its commit. github_read_file does not.
  public static AIGitHubService.FileContent fileIn(Object output) {
    if (output instanceof Map<String, Object>)
      output = ((Map<String, Object>) output).get('file');
    return output instanceof AIGitHubService.FileContent
      ? (AIGitHubService.FileContent) output
      : null;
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
  // Every file below a small folder in one answer, so an agent does not open
  // folders one by one. Null means: list only the folder itself.
  private static final Integer COMPLETE_FILES = 100;
  private List<Object> filesBelow(
    AIProjectGitHubService.Context c,
    String tree,
    String path
  ) {
    if (
      String.isBlank(tree) ||
      !Pattern.matches('[a-fA-F0-9]{40}', tree) ||
      Limits.getCallouts() + 2 > Limits.getLimitCallouts()
    )
      return null;
    AIGitHubService.Result index = AIGitHubService.getRepositoryTree(
      c.owner,
      c.repo,
      tree,
      true
    );
    if (index.error != null || index.tree.sha != tree)
      return null;
    String prefix = String.isBlank(path) || path == '/' ? '' : path + '/';
    List<Object> files = new List<Object>();
    for (AIGitHubService.TreeEntry e : index.tree.tree) {
      if (
        e.type == 'tree' ||
        !e.path.startsWith(prefix) ||
        AIRepositoryPolicy.blocked(e.path)
      )
        continue;
      if (files.size() == COMPLETE_FILES)
        return null;
      files.add(
        new Map<String, String>{
          'path' => e.path,
          'type' => e.type == 'commit'
            ? 'submodule'
            : e.mode == '120000' ? 'symlink' : 'file'
        }
      );
    }
    return files.isEmpty() || JSON.serialize(files).length() > remainingChars
      ? null
      : files;
  }
  // GitHub code search cannot constrain results to the authorized snapshot.
  private AIToolTypes.Result searchCode(
    AIProjectGitHubService.Context c,
    String ref,
    String tree,
    String path,
    String query
  ) {
    AIToolTypes.Result r = new AIToolTypes.Result();
    List<AIGitHubService.Entry> entries = new List<AIGitHubService.Entry>();
    if (path == null || path == '') {
      if (String.isBlank(tree) || !Pattern.matches('[a-fA-F0-9]{40}', tree))
        return r.fail('INVALID_RESPONSE', 'Missing pinned tree.');
      AIGitHubService.Result index = AIGitHubService.getRepositoryTree(
        c.owner,
        c.repo,
        tree,
        true
      );
      if (index.error != null)
        return failed(index);
      if (index.tree.sha != tree)
        return r.fail('INVALID_RESPONSE', 'Tree SHA mismatch.');
      for (AIGitHubService.TreeEntry e : index.tree.tree)
        if (e.type == 'blob' && e.mode != '120000')
          entries.add(e);
    } else {
      AIGitHubService.Result dir = AIGitHubService.listDirectoryContents(
        c.owner,
        c.repo,
        path,
        ref
      );
      if (dir.error != null)
        return failed(dir);
      for (AIGitHubService.DirectoryEntry e : dir.entries)
        if (e.type == 'file')
          entries.add(e);
    }
    List<Object> hits = new List<Object>();
    List<String> candidates = new List<String>();
    List<String> others = new List<String>();
    for (AIGitHubService.Entry e : entries) {
      if (Limits.getCpuTime() + 1000 >= Limits.getLimitCpuTime()) {
        r.truncated = true;
        break;
      }
      if (!validPath(e.path, true) || AIRepositoryPolicy.blocked(e.path))
        continue;
      Boolean matched = e.path.containsIgnoreCase(query);
      if (matched)
        append(
          r,
          hits,
          new Map<String, Object>{ 'path' => e.path, 'kind' => 'path' }
        );
      if (e.size > AIGitHubService.MAX_FILE_BYTES)
        r.truncated = true;
      else if (matched)
        candidates.add(e.path);
      else
        others.add(e.path);
    }
    candidates.addAll(others);
    Integer scanned = 0, attempts = 0;
    // At most five passes. The heap check stops the search before the limit.
    // code-analyzer-suppress(regex:AvoidGetHeapSizeInLoop)
    for (String candidate : candidates) {
      if (
        attempts >= 5 ||
        remainingChars <= 0 ||
        Limits.getCallouts() >= Limits.getLimitCallouts() ||
        Limits.getCpuTime() + 1500 >= Limits.getLimitCpuTime() ||
        Limits.getHeapSize() + 2000000 >= Limits.getLimitHeapSize()
      ) {
        r.truncated = true;
        break;
      }
      attempts++;
      AIGitHubService.Result file = AIGitHubService.getFileContents(
        c.owner,
        c.repo,
        candidate,
        ref
      );
      if (file.error != null) {
        if (
          !new Set<String>{
              'BINARY_FILE',
              'UNSUPPORTED_ENCODING',
              'FILE_TOO_LARGE',
              'RESPONSE_TOO_LARGE'
            }
            .contains(file.error.code)
        )
          return failed(file);
        r.truncated = true;
        continue;
      }
      String content = file.file.content;
      if (AIRepositoryPolicy.sensitive(content)) {
        r.truncated = true;
        continue;
      }
      scanned++;
      Integer pos = content.toLowerCase().indexOf(query.toLowerCase());
      if (pos >= 0)
        append(
          r,
          hits,
          new Map<String, Object>{
            'path' => candidate,
            'kind' => 'content',
            'line' => 1 + content.left(pos).countMatches('\n')
          }
        );
    }
    r.output = new Map<String, Object>{
      'commitSha' => ref,
      'matches' => hits,
      'filesScanned' => scanned
    };
    r.success = true;
    return r;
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
    if (name == 'request_validation')
      return AIRunService.validationTool(invocation);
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
    Boolean explore =
      name == 'list_files' ||
      name == 'read_file' ||
      name == 'search_code';
    String tree = invocation.treeSha;
    if (explore) {
      if (!validPath(path, name == 'read_file'))
        return result.fail(
          'INVALID_ARGUMENTS',
          'Use a relative repository path.'
        );
      if (
        String.isNotBlank(path) &&
        path != '/' &&
        AIRepositoryPolicy.blocked(path)
      )
        return result.fail(
          'SENSITIVE_FILE',
          'Credential paths are restricted.'
        );
      String query = (String) args.get('query');
      if (
        name == 'search_code' &&
        (String.isBlank(query) ||
        query.length() > 128 ||
        Pattern.compile('[\\x00-\\x1f\\x7f]').matcher(query).find() ||
        AIRepositoryPolicy.sensitive(query))
      )
        return result.fail(
          'INVALID_ARGUMENTS',
          'Use a non-sensitive single-line query of 1-128 characters.'
        );
      if (invocation.commitSha == null) {
        data = AIProjectContextService.resolveHead(c);
        if (data.error != null)
          return failed(data);
        ref = data.branch.head.sha;
        tree = data.branch.head.head?.tree?.sha;
      }
      if (name == 'search_code')
        return searchCode(c, ref, tree, path, query);
      if (name == 'list_files') {
        List<Object> files = filesBelow(c, tree, path);
        if (files != null) {
          result.output = new Map<String, Object>{
            'commitSha' => ref,
            'entries' => files,
            'complete' => true
          };
          result.success = true;
          return result;
        }
      }
    }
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
      when 'github_list_directory',
        'github_read_file',
        'list_files',
        'read_file' {
        Boolean file = name == 'github_read_file' || name == 'read_file';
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
            result.truncated = text.length() > FILE_CHARS;
            data.file.content = text.left(FILE_CHARS);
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
              if (explore && AIRepositoryPolicy.blocked(entry.path))
                continue;
              if (!explore && invocation.commitSha == null)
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
    if (explore)
      result.output = new Map<String, Object>{
        'commitSha' => ref,
        (name == 'read_file' ? 'file' : 'entries') => result.output
      };
    result.success = true;
    return result;
  }
}
