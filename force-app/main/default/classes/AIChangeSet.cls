public with sharing class AIChangeSet {
  public class InvalidException extends Exception {
  }
  public class Change {
    public String operation, path, content, originalSha;
  }
  public String schemaVersion,
    changeSetId,
    summary,
    commitMessage,
    tests,
    limitations;
  public List<Change> files;
  public class Evidence {
    public String repositoryId, baseCommit;
    public Map<String, String> originals = new Map<String, String>();
  }
  public class Artifact {
    public AIChangeSet proposal;
    public Evidence evidence;
    public List<AIRemediation.Cycle> history;
    public AIRemediation.Cycle correction;
    public Id originalPublication;
    public String featureBranch;
  }
  public static void check(Boolean ok, String reason) {
    if (ok != true)
      throw new InvalidException(reason);
  }
  // One hash of the paths and operations, or of the content as well.
  public String digest(Boolean withContent) {
    List<String> parts = new List<String>();
    for (Change item : files)
      parts.add(
        item.operation +
          ':' +
          item.path +
          ':' +
          (withContent ? hash(item.content) : '')
      );
    parts.sort();
    return hash(JSON.serialize(parts));
  }
  public static String hash(String value) {
    return EncodingUtil.convertToHex(
      Crypto.generateDigest('SHA-256', Blob.valueOf(value))
    );
  }
  public static String sha(String value) {
    check(
      value != null && Pattern.matches('[a-f0-9]{40}', value),
      'INVALID_SHA'
    );
    return value;
  }
  // These files control the checks, or instruct later agents. A change to one
  // could hide a defect, so a person makes it outside AgentOps.
  private static final Pattern GUARDED = Pattern.compile(
    '(?i)(^|.*/)(agents\\.md|claude\\.md|package(-lock)?\\.json|sfdx-project\\.json|(jest|eslint|prettier|babel)\\.config\\.[a-z]+|code-analyzer\\.ya?ml)'
  );
  private static void path(String value) {
    check(
      value == null || !GUARDED.matcher(value).matches(),
      'RESTRICTED_PATH'
    );
    check(
      value != null &&
        value.length() <= 200 &&
        !AIRepositoryPolicy.blocked(value) &&
        !value.endsWith('/') &&
        !Pattern.compile(
            '(?i)(credential|password|secret|token|private[-_]?key)'
          )
          .matcher(value)
          .find(),
      'RESTRICTED_PATH'
    );
    check(!value.startsWith('/') && !value.contains('//'), 'INVALID_PATH');
    for (String part : value.split('/'))
      check(
        Pattern.matches('[A-Za-z0-9_][A-Za-z0-9_.-]{0,99}', part) &&
        !part.endsWith('.'),
        'INVALID_PATH'
      );
    check(
      Pattern.matches(
        '(?i).+\\.(cls|trigger|js|ts|css|html|xml|json|md|txt|java|py|csv|yaml|yml)',
        value
      ),
      'TEXT_FILES_ONLY'
    );
  }
  private static Integer bytes(String content) {
    check(
      content != null &&
        !Pattern.compile('[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F\\x7F]')
          .matcher(content)
          .find() &&
        !AIRepositoryPolicy.sensitive(content),
      'INVALID_CONTENT'
    );
    Integer n = Blob.valueOf(content).size();
    check(n <= 20000, 'FILE_TOO_LARGE');
    return n;
  }
  // The application owns both the JSON schema and the independent validation below.
  private static Map<String, Object> objectSchema(Map<String, Object> fields) {
    return new Map<String, Object>{
      'type' => 'object',
      'properties' => fields,
      'required' => new List<String>(fields.keySet()),
      'additionalProperties' => false
    };
  }
  private static Map<String, Object> textSchema(String regex) {
    return new Map<String, Object>{ 'type' => 'string', 'pattern' => regex };
  }
  public static Map<String, Object> responseFormat() {
    Map<String, Object> fileSchema = objectSchema(
      new Map<String, Object>{
        'operation' => new Map<String, Object>{
          'type' => 'string',
          'enum' => new List<String>{ 'CREATE', 'UPDATE', 'DELETE' }
        },
        'path' => textSchema('\\S'),
        'content' => new Map<String, Object>{
          'type' => new List<String>{ 'string', 'null' },
          'description' => 'Complete UTF-8 file text, null only for DELETE.'
        },
        'originalSha' => new Map<String, Object>{
          'type' => new List<String>{ 'string', 'null' },
          'pattern' => '^[a-f0-9]{40}$',
          'description' => 'Original blob SHA, null only for CREATE.'
        }
      }
    );
    Map<String, Object> schema = objectSchema(
      new Map<String, Object>{
        'schemaVersion' => new Map<String, Object>{
          'type' => 'string',
          'enum' => new List<String>{ '1' }
        },
        'changeSetId' => textSchema('^[A-Za-z0-9_-]{1,64}$'),
        'summary' => textSchema('\\S'),
        'commitMessage' => textSchema('^[!-~][ -~]{0,119}$'),
        'tests' => textSchema('\\S'),
        'limitations' => textSchema('\\S'),
        'files' => new Map<String, Object>{
          'type' => new List<String>{ 'array', 'null' },
          'minItems' => 1,
          'maxItems' => 5,
          'items' => fileSchema
        }
      }
    );
    return new Map<String, Object>{
      'type' => 'json_schema',
      'name' => 'agentops_change_set_v1',
      'strict' => true,
      'schema' => schema
    };
  }
  public static final Map<String, String> guidance = new Map<String, String>{
    'INVALID_SCHEMA_VERSION' => 'schemaVersion must be the string "1".',
    'INVALID_CHANGE_SET_ID' => 'changeSetId must contain 1-64 letters, digits, underscores or hyphens.',
    'MISSING_SUMMARY' => 'Provide a nonblank implementation summary.',
    'MISSING_TESTS' => 'Describe the proposed tests in a nonblank string.',
    'MISSING_LIMITATIONS' => 'Describe limitations or state that none are known.',
    'INVALID_COMMIT_MESSAGE' => 'Use a single printable ASCII commit subject of 1-120 characters.',
    'REPOSITORY_READ_REQUIRED' => 'The Developer must successfully read the repository tree, a directory or a file before proposing changes.',
    'PROPOSAL_UNAVAILABLE' => 'The Developer could not propose the full change. Check the tool trace, requested paths and available repository context.',
    'CORRECTION_SCOPE_DENIED' => 'Only update original implementation files. Review protected paths and test integrity.',
    'REPEATED_CORRECTION' => 'Repeated proposal. Review the failure with a human.',
    'INVALID_XML' => 'A proposed file is not valid XML. Return the complete file and close every element once.',
    'INVALID_FILE_COUNT' => 'Propose 1-5 complete file changes. Check repository evidence and request scope.'
  };
  public void validate() {
    check('1'.equals(schemaVersion), 'INVALID_SCHEMA_VERSION');
    check(
      changeSetId != null &&
      Pattern.matches('[A-Za-z0-9_-]{1,64}', changeSetId),
      'INVALID_CHANGE_SET_ID'
    );
    check(String.isNotBlank(summary), 'MISSING_SUMMARY');
    check(String.isNotBlank(tests), 'MISSING_TESTS');
    check(String.isNotBlank(limitations), 'MISSING_LIMITATIONS');
    check(
      String.isNotBlank(commitMessage) &&
      Pattern.matches('[ -~]{1,120}', commitMessage),
      'INVALID_COMMIT_MESSAGE'
    );
    check(
      files != null && files.size() > 0 && files.size() <= 5,
      'INVALID_FILE_COUNT'
    );
    Set<String> paths = new Set<String>();
    Integer total = 0;
    for (Change f : files) {
      check(
        f != null &&
        new Set<String>{ 'CREATE', 'UPDATE', 'DELETE' }.contains(f.operation),
        'INVALID_OPERATION'
      );
      path(f.path);
      String key = f.path.toLowerCase();
      for (String prior : paths)
        check(
          !prior.startsWith(key + '/') && !key.startsWith(prior + '/'),
          'PATH_CONFLICT'
        );
      check(paths.add(key), 'DUPLICATE_PATH');
      if (f.operation == 'CREATE')
        check(f.originalSha == null, 'UNEXPECTED_ORIGINAL');
      else
        sha(f.originalSha);
      if (f.operation == 'DELETE')
        check(f.content == null, 'DELETE_CONTENT');
      else {
        total += bytes(f.content);
        if (key.endsWith('.xml'))
          check(wellFormed(f.content), 'INVALID_XML');
      }
    }
    check(total <= 50000, 'CHANGE_SET_TOO_LARGE');
  }
  private static Boolean wellFormed(String content) {
    try {
      new Dom.Document().load(content);
      return true;
    } catch (XmlException e) {
      return false;
    }
  }
  public static AIChangeSet parse(String raw) {
    check(
      raw != null &&
        Blob.valueOf(raw).size() <= 65000 &&
        !AIRepositoryPolicy.sensitive(raw),
      'INVALID_PROPOSAL'
    );
    check(
      raw.trim().startsWith('{') && raw.trim().endsWith('}'),
      'INVALID_JSON'
    );
    Boolean hasFiles = false;
    JSONParser parser = JSON.createParser(raw);
    List<Set<String>> stack = new List<Set<String>>();
    while (parser.nextToken() != null) {
      JSONToken t = parser.getCurrentToken();
      if (t == JSONToken.START_OBJECT)
        stack.add(new Set<String>());
      else if (t == JSONToken.END_OBJECT)
        stack.remove(stack.size() - 1);
      else if (t == JSONToken.FIELD_NAME) {
        if (stack.size() == 1 && parser.getText() == 'files')
          hasFiles = true;
        check(
          stack[stack.size() - 1].add(parser.getText().toLowerCase()),
          'DUPLICATE_KEY'
        );
      } else
        check(
          t == JSONToken.START_ARRAY ||
            t == JSONToken.END_ARRAY ||
            t == JSONToken.VALUE_STRING ||
            t == JSONToken.VALUE_NULL,
          'INVALID_TYPE'
        );
      if (stack.isEmpty() && t == JSONToken.END_OBJECT) {
        check(parser.nextToken() == null, 'TRAILING_DATA');
        break;
      }
    }
    AIChangeSet proposal = (AIChangeSet) JSON.deserializeStrict(
      raw,
      AIChangeSet.class
    );
    check(!hasFiles || proposal.files != null, 'PROPOSAL_UNAVAILABLE');
    proposal.validate();
    check(
      !AIRepositoryPolicy.sensitive(JSON.serialize(proposal)),
      'SENSITIVE_PROPOSAL'
    );
    return proposal;
  }
  public static AIGitHubService.Repository repository(
    AIToolLoop.Snapshot snap
  ) {
    AIGitHubService.Result r = AIGitHubService.getRepository(
      snap.owner,
      snap.repo
    );
    check(r.error == null, r.error?.code);
    check(
      r.repository.id != null &&
        (snap.owner +
          '/' +
          snap.repo)
          .equalsIgnoreCase(r.repository.full_name) &&
        String.isNotBlank(r.repository.default_branch),
      'REPOSITORY_CHANGED'
    );
    return r.repository;
  }
  public String capture(AIToolLoop.Snapshot snap) {
    return capture(snap, null);
  }
  public String capture(AIToolLoop.Snapshot snap, AIExecutionContext ctx) {
    Artifact a = new Artifact();
    a.proposal = this;
    a.evidence = new Evidence();
    a.evidence.repositoryId = String.valueOf(repository(snap).id);
    a.evidence.baseCommit = snap.commitSha;
    AIGitHubService.Result tree = AIGitHubService.getRepositoryTree(
      snap.owner,
      snap.repo,
      sha(snap.treeSha),
      true
    );
    check(tree.error == null, tree.error?.code);
    check(snap.treeSha.equals(tree.tree.sha), 'TREE_CHANGED');
    Integer total = 0;
    for (Change f : files) {
      AIGitHubService.TreeEntry found;
      for (AIGitHubService.TreeEntry item : tree.tree.tree) {
        if (item.path == f.path)
          found = item;
        if (f.path.toLowerCase().startsWith(item.path.toLowerCase() + '/'))
          check(
            item.type == 'tree' && f.path.startsWith(item.path + '/'),
            'UNSAFE_PARENT'
          );
      }
      if (f.operation == 'CREATE') {
        check(found == null, 'FILE_EXISTS');
        continue;
      }
      check(
        found != null &&
          found.path.equals(f.path) &&
          found.type == 'blob' &&
          found.mode == '100644' &&
          f.originalSha.equals(found.sha) &&
          found.size <= 20000,
        'ORIGINAL_MISMATCH'
      );
      AIGitHubService.Result prior = AIGitHubService.getFileContents(
        snap.owner,
        snap.repo,
        f.path,
        sha(snap.commitSha)
      );
      check(prior.error == null, prior.error?.code);
      check(
        f.originalSha.equals(prior.file.sha) &&
        (f.operation == 'DELETE' || !prior.file.content.equals(f.content)),
        'UNCHANGED_OR_STALE'
      );
      total += bytes(prior.file.content);
      check(total <= 50000, 'ORIGINALS_TOO_LARGE');
      a.evidence.originals.put(f.path, prior.file.content);
    }
    if (ctx?.fix != null)
      AIRemediation.protect(ctx, a);
    String body = JSON.serialize(a);
    check(Blob.valueOf(body).size() <= 125000, 'ARTIFACT_TOO_LARGE');
    return body;
  }
}
