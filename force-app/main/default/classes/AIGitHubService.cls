public with sharing class AIGitHubService {
  public static final Integer MAX_FILE_BYTES = 65536;
  public static final Integer MAX_ENTRIES = 500;
  public static final Integer MAX_PAGES = 3;
  public class GitUser {
    public String login;
  }
  public class Repository {
    public Long id;
    public String full_name;
    public String default_branch;
  }
  public class CommitRef {
    public String sha;
    // The client maps both levels of GitHub's reserved "commit" key to head.
    public CommitDetails head;
  }
  public class CommitDetails {
    public TreeRef tree;
  }
  public class TreeRef {
    public String sha;
  }
  public class Branch {
    public String name;
    public CommitRef head;
  }
  public virtual class Entry {
    public String path;
    public String type;
    public String sha;
    public Integer size;
  }
  public class DirectoryEntry extends Entry {
    public String name;
  }
  public class TreeEntry extends Entry {
    public String mode;
  }
  public class RepositoryTree {
    public String sha;
    public Boolean truncated;
    public List<TreeEntry> tree;
  }
  public class FileContent extends Entry {
    public String encoding;
    public String content;
  }
  public class RateEnvelope {
    public AIGitHubClient.Rate rate;
  }
  public class Result extends AIGitHubClient.Response {
    public GitUser account;
    public Repository repository;
    public List<Branch> branches;
    public Branch branch;
    public List<DirectoryEntry> entries;
    public FileContent file;
    public RepositoryTree tree;
    public AIGitHubClient.Rate rate;
    public Integer nextPage;
  }
  private static Result invalid() {
    Result r = new Result();
    r.fail(
      'INVALID_INPUT',
      'Check owner, repository, path, reference and page bounds.'
    );
    return r;
  }
  private static void malformed(Result r) {
    if (r.error == null)
      r.fail('INVALID_RESPONSE', 'Missing or invalid GitHub fields.');
  }
  public static Boolean validRepository(String owner, String repo) {
    return String.isNotBlank(owner) &&
      String.isNotBlank(repo) &&
      Pattern.matches('[a-zA-Z0-9-]{1,100}', owner) &&
      Pattern.matches('[a-zA-Z0-9_.-]{1,100}', repo) &&
      repo != '.' &&
      repo != '..';
  }
  private static Boolean safe(String value) {
    return String.isNotBlank(value) &&
      value.length() <= 1024 &&
      !value.startsWith('/') &&
      !value.endsWith('/') &&
      !value.contains('//') &&
      !value.contains('\\') &&
      !Pattern.compile('[\\x00-\\x1f\\x7f]').matcher(value).find() &&
      !('/' + value + '/').contains('/../') &&
      !('/' + value + '/').contains('/./');
  }
  private static Boolean validRef(String value) {
    return safe(value) &&
      !value.contains('..') &&
      !value.contains(' ') &&
      !value.contains(':');
  }
  private static List<String> base(String owner, String repo) {
    return new List<String>{ 'repos', owner, repo };
  }
  public static Result getAuthenticatedUser() {
    Result r = new Result();
    GitUser u = (GitUser) AIGitHubClient.get(
      new List<String>{ 'user' },
      null,
      GitUser.class,
      r
    );
    if (
      u == null ||
      String.isBlank(u.login) ||
      !Pattern.matches('[a-zA-Z0-9_-]{1,100}', u.login)
    )
      malformed(r);
    else
      r.account = u;
    return r;
  }
  public static Result getRepository(String owner, String repo) {
    if (!validRepository(owner, repo))
      return invalid();
    Result r = new Result();
    Repository data = (Repository) AIGitHubClient.get(
      base(owner, repo),
      null,
      Repository.class,
      r
    );
    if (data == null || data.full_name != owner + '/' + repo)
      malformed(r);
    else
      r.repository = data;
    return r;
  }
  private static Boolean validBranch(Branch b) {
    return b != null && validRef(b.name) && String.isNotBlank(b.head?.sha);
  }
  public static Result listBranches(String owner, String repo) {
    return listBranches(owner, repo, 1, 100, 1);
  }
  public static Result listBranches(
    String owner,
    String repo,
    Integer firstPage,
    Integer pageSize,
    Integer pages
  ) {
    if (
      !validRepository(owner, repo) ||
      firstPage == null ||
      firstPage < 1 ||
      firstPage > 1000000 ||
      pageSize == null ||
      pageSize < 1 ||
      pageSize > 100 ||
      pages == null ||
      pages < 1 ||
      pages > MAX_PAGES
    )
      return invalid();
    List<String> parts = base(owner, repo);
    parts.add('branches');
    List<Branch> accumulated = new List<Branch>();
    Result r;
    for (Integer i = 0; i < pages; i++) {
      r = new Result();
      Integer page = firstPage + i;
      List<Branch> batch = (List<Branch>) AIGitHubClient.get(
        parts,
        new Map<String, String>{
          'per_page' => String.valueOf(pageSize),
          'page' => String.valueOf(page)
        },
        List<Branch>.class,
        r
      );
      if (batch == null || batch.size() > pageSize) {
        malformed(r);
        return r;
      }
      for (Branch b : batch) {
        if (!validBranch(b)) {
          malformed(r);
          return r;
        }
      }
      accumulated.addAll(batch);
      if (batch.size() < pageSize)
        break;
      r.nextPage = page + 1;
    }
    r.branches = accumulated;
    return r;
  }
  public static Result getBranch(String owner, String repo, String branch) {
    if (!validRepository(owner, repo) || !validRef(branch))
      return invalid();
    Result r = new Result();
    List<String> parts = base(owner, repo);
    parts.add('branches');
    parts.add(branch);
    Branch b = (Branch) AIGitHubClient.get(parts, null, Branch.class, r);
    if (!validBranch(b) || !branch.equals(b.name))
      malformed(r);
    else
      r.branch = b;
    return r;
  }
  public static Result listDirectoryContents(
    String owner,
    String repo,
    String path,
    String ref
  ) {
    return contents(owner, repo, path, ref, false);
  }
  public static Result getFileContents(
    String owner,
    String repo,
    String path,
    String ref
  ) {
    return contents(owner, repo, path, ref, true);
  }
  private static Boolean validEntry(Entry item) {
    return item != null &&
      safe(item.path) &&
      String.isNotBlank(item.type) &&
      String.isNotBlank(item.sha);
  }
  private static Result contents(
    String owner,
    String repo,
    String path,
    String ref,
    Boolean wantFile
  ) {
    Boolean root = path == null || path == '' || path == '/';
    if (
      !validRepository(owner, repo) ||
      (ref != null && !validRef(ref)) ||
      (root ? wantFile : !safe(path))
    )
      return invalid();
    List<String> parts = base(owner, repo);
    parts.add('contents');
    if (!root)
      parts.addAll(path.split('/'));
    Map<String, String> params = ref == null
      ? null
      : new Map<String, String>{ 'ref' => ref };
    Result r = new Result();
    if (wantFile) {
      FileContent f = (FileContent) AIGitHubClient.get(
        parts,
        params,
        FileContent.class,
        r
      );
      if (
        !validEntry(f) ||
        !path.equals(f.path) ||
        f.type != 'file' ||
        f.size == null ||
        f.size < 0
      )
        malformed(r);
      else
        decode(f, r);
    } else {
      List<DirectoryEntry> items = (List<DirectoryEntry>) AIGitHubClient.get(
        parts,
        params,
        List<DirectoryEntry>.class,
        r
      );
      if (items == null)
        malformed(r);
      else if (items.size() > MAX_ENTRIES)
        r.fail('ENTRY_LIMIT', 'Directory exceeds entry limit.');
      else {
        for (DirectoryEntry item : items) {
          if (!validEntry(item) || String.isBlank(item.name)) {
            malformed(r);
            return r;
          }
        }
        r.entries = items;
      }
    }
    return r;
  }
  private static void decode(FileContent f, Result r) {
    if (f.size > MAX_FILE_BYTES) {
      r.fail('FILE_TOO_LARGE', 'File exceeds 64 KiB.');
      return;
    }
    if (f.encoding != 'base64') {
      r.fail('UNSUPPORTED_ENCODING', 'Expected Base64.');
      return;
    }
    if (f.content == null) {
      malformed(r);
      return;
    }
    String encoded = f.content.replace('\n', '').replace('\r', '');
    if (encoded.length() > 87384) {
      r.fail('FILE_TOO_LARGE', 'Encoded file exceeds limit.');
      return;
    }
    try {
      Blob bytes = encoded == ''
        ? Blob.valueOf('')
        : EncodingUtil.base64Decode(encoded);
      if (
        bytes.size() != f.size ||
        !EncodingUtil.base64Encode(bytes).equals(encoded)
      ) {
        malformed(r);
        return;
      }
      f.content = bytes.toString();
      if (
        Pattern.compile('[\\x00-\\x08\\x0B\\x0E-\\x1F\\x7F]')
          .matcher(f.content)
          .find()
      ) {
        r.fail('BINARY_FILE', 'Binary control bytes detected.');
        return;
      }
      f.encoding = 'utf-8';
      r.file = f;
    } catch (Exception ignored) {
      r.fail('BINARY_FILE', 'Invalid Base64 or non-UTF-8 data.');
    }
  }
  public static Result getRepositoryTree(
    String owner,
    String repo,
    String treeSha,
    Boolean recursive
  ) {
    if (
      !validRepository(owner, repo) ||
      !validRef(treeSha) ||
      recursive == null
    )
      return invalid();
    Result r = new Result();
    List<String> parts = base(owner, repo);
    parts.addAll(new List<String>{ 'git', 'trees', treeSha });
    RepositoryTree data = (RepositoryTree) AIGitHubClient.get(
      parts,
      recursive ? new Map<String, String>{ 'recursive' => '1' } : null,
      RepositoryTree.class,
      r
    );
    if (
      data == null ||
      data.tree == null ||
      data.truncated == null ||
      String.isBlank(data.sha)
    )
      malformed(r);
    else if (data.truncated)
      r.fail('TRUNCATED_TREE', 'GitHub returned an incomplete tree.');
    else if (data.tree.size() > MAX_ENTRIES)
      r.fail('ENTRY_LIMIT', 'Tree exceeds entry limit.');
    else {
      for (TreeEntry item : data.tree) {
        if (!validEntry(item)) {
          malformed(r);
          return r;
        }
      }
      r.tree = data;
    }
    return r;
  }
  public static Result getRateLimit() {
    Result r = new Result();
    RateEnvelope data = (RateEnvelope) AIGitHubClient.get(
      new List<String>{ 'rate_limit' },
      null,
      RateEnvelope.class,
      r
    );
    if (data?.rate?.remaining == null || data.rate.reset == null)
      malformed(r);
    else
      r.rate = data.rate;
    return r;
  }
}
