@IsTest
private class AIGitHubServiceTest {
  private static final String BRANCH = '{"name":"feature/x","commit":{"sha":"abc"}}';
  private static final String ENTRY = '{"path":"src/a.txt","type":"file","name":"a.txt","sha":"abc"}';
  private class Mock implements HttpCalloutMock {
    String path;
    Integer status;
    String body;
    Mock(String path, Integer status, String body) {
      this.path = path;
      this.status = status;
      this.body = body;
    }
    public HttpResponse respond(HttpRequest req) {
      Assert.areEqual('GET', req.getMethod());
      Assert.areEqual('callout:AgentOps_GitHub' + path, req.getEndpoint());
      if (status == null)
        throw new CalloutException(body);
      HttpResponse res = new HttpResponse();
      res.setStatusCode(status);
      res.setHeader('X-RateLimit-Remaining', '12');
      res.setHeader('X-RateLimit-Reset', '1800000000');
      if (status == 429)
        res.setHeader('Retry-After', '60');
      res.setBody(body);
      if (path.endsWith('page=1')) {
        path = path.replace('&page=1', '&page=2');
        body = '[]';
      }
      return res;
    }
  }
  private static void mock(String path, String body) {
    Test.setMock(
      HttpCalloutMock.class,
      new Mock('/repos/org/demo/' + path, 200, body)
    );
  }
  private static void check(AIGitHubService.Result r, String code) {
    Assert.areEqual(code, r.error?.code);
    if (code == null)
      Assert.areEqual(200, r.statusCode);
  }
  @IsTest
  static void metadata() {
    Test.setMock(
      HttpCalloutMock.class,
      new Mock('/user', 200, '{"login":"octocat"}')
    );
    Assert.areEqual(
      'octocat',
      AIGitHubService.getAuthenticatedUser().account.login
    );
    Test.setMock(
      HttpCalloutMock.class,
      new Mock(
        '/repos/org/demo',
        200,
        '{"full_name":"Org/demo","default_branch":"develop"}'
      )
    );
    Assert.areEqual(
      'develop',
      AIGitHubService.getRepository('org', 'demo').repository.default_branch
    );
    Test.setMock(
      HttpCalloutMock.class,
      new Mock(
        '/rate_limit',
        200,
        '{"rate":{"limit":60,"remaining":44,"reset":1800000000,"used":16}}'
      )
    );
    AIGitHubService.Result r = AIGitHubService.getRateLimit();
    check(r, null);
    Assert.areEqual(44, r.rate.remaining);
    Assert.areEqual(12, r.quota.remaining);
    Assert.areEqual(1800000000L, r.quota.reset);
  }
  @IsTest
  static void branches() {
    mock('branches/feature%2Fx', BRANCH);
    Assert.areEqual(
      'abc',
      AIGitHubService.getBranch('org', 'demo', 'feature/x').branch.head.sha
    );
    mock('branches?per_page=100&page=1', '[' + BRANCH + ']');
    Assert.areEqual(
      1,
      AIGitHubService.listBranches('org', 'demo').branches.size()
    );
    mock('branches?per_page=1&page=1', '[' + BRANCH + ']');
    AIGitHubService.Result r = AIGitHubService.listBranches(
      'org',
      'demo',
      1,
      1,
      2
    );
    check(r, null);
    Assert.areEqual(1, r.branches.size());
    Assert.isNull(r.nextPage);
    Assert.areEqual(4, Limits.getCallouts());
    mock('branches?per_page=1&page=3', '[' + BRANCH + ']');
    Assert.areEqual(
      4,
      AIGitHubService.listBranches('org', 'demo', 3, 1, 1).nextPage
    );
  }
  @IsTest
  static void directories() {
    mock('contents', '[]');
    Assert.areEqual(
      0,
      AIGitHubService.listDirectoryContents('org', 'demo', '/', null)
        .entries.size()
    );
    mock('contents/src/A%20%23%2B?ref=feature%2Fx', '[' + ENTRY + ']');
    Assert.areEqual(
      'a.txt',
      AIGitHubService.listDirectoryContents(
          'org',
          'demo',
          'src/A #+',
          'feature/x'
        )
        .entries[0]
        .name
    );
    mock('contents', '[{}]');
    check(
      AIGitHubService.listDirectoryContents('org', 'demo', null, null),
      'INVALID_RESPONSE'
    );
  }
  private static AIGitHubService.Result file(
    String encoding,
    String data,
    Integer size
  ) {
    mock(
      'contents/src/a.txt?ref=v1.0',
      JSON.serialize(
        new Map<String, Object>{
          'type' => 'file',
          'path' => 'src/a.txt',
          'sha' => 'abc',
          'encoding' => encoding,
          'content' => data,
          'size' => size
        }
      )
    );
    return AIGitHubService.getFileContents('org', 'demo', 'src/a.txt', 'v1.0');
  }
  @IsTest
  static void files() {
    Assert.areEqual('hello', file('base64', 'aGVs\nbG8=', 5).file.content);
    check(file('none', '', 0), 'UNSUPPORTED_ENCODING');
    check(file('base64', 'AA==', 1), 'BINARY_FILE');
    check(file('base64', '/w==', 1), 'BINARY_FILE');
    check(file('base64', 'YQ==', 2), 'INVALID_RESPONSE');
    check(file('base64', '', 65537), 'FILE_TOO_LARGE');
    check(file('base64', 'A'.repeat(87388), 1), 'FILE_TOO_LARGE');
  }
  @IsTest
  static void trees() {
    mock(
      'git/trees/develop',
      '{"sha":"abc","truncated":false,"tree":[' + ENTRY + ']}'
    );
    Assert.areEqual(
      'src/a.txt',
      AIGitHubService.getRepositoryTree('org', 'demo', 'develop', false)
        .tree.tree[0]
        .path
    );
    mock(
      'git/trees/abc?recursive=1',
      '{"sha":"abc","truncated":true,"tree":[]}'
    );
    check(
      AIGitHubService.getRepositoryTree('org', 'demo', 'abc', true),
      'TRUNCATED_TREE'
    );
    mock(
      'git/trees/abc',
      '{"sha":"abc","truncated":false,"tree":[' + '{},'.repeat(500) + '{}]}'
    );
    check(
      AIGitHubService.getRepositoryTree('org', 'demo', 'abc', false),
      'ENTRY_LIMIT'
    );
  }
  @IsTest
  static void invalidInputs() {
    check(
      AIGitHubService.getRepository('https://example.org', 'demo'),
      'INVALID_INPUT'
    );
    check(
      AIGitHubService.getFileContents('org', 'demo', '../secret', null),
      'INVALID_INPUT'
    );
    check(AIGitHubService.getBranch('org', 'demo', 'a/../b'), 'INVALID_INPUT');
    check(
      AIGitHubService.listBranches('org', 'demo', 1, 100, 4),
      'INVALID_INPUT'
    );
    check(
      AIGitHubService.listBranches('org', 'demo', 1, 101, 1),
      'INVALID_INPUT'
    );
    check(
      AIGitHubService.getRepositoryTree('org', 'demo', '', false),
      'INVALID_INPUT'
    );
    Assert.areEqual(0, Limits.getCallouts());
  }
  private static void failure(Integer status, String body, String code) {
    Test.setMock(
      HttpCalloutMock.class,
      new Mock('/repos/org/demo/contents/file', status, body)
    );
    AIGitHubService.Result r = AIGitHubService.getFileContents(
      'org',
      'demo',
      'file',
      null
    );
    check(r, code);
    Assert.areEqual(status, r.statusCode);
    Assert.isNull(r.file);
    Assert.isFalse(r.error.message.contains('private'));
    if (status == 429)
      Assert.areEqual(60, r.quota.retryAfter);
  }
  @IsTest
  static void failures() {
    failure(400, 'private', 'BAD_REQUEST');
    failure(401, '{"message":"Bad credentials"}', 'UNAUTHORIZED');
    failure(403, '{"message":"private"}', 'FORBIDDEN');
    failure(403, 'secondary rate limit', 'RATE_LIMITED');
    failure(404, 'private', 'NOT_FOUND_OR_HIDDEN');
    failure(429, '', 'RATE_LIMITED');
    failure(503, 'private', 'SERVER_ERROR');
    failure(200, '{', 'INVALID_RESPONSE');
    failure(200, '{}', 'INVALID_RESPONSE');
    failure(null, 'Read timed out', 'TIMEOUT');
    failure(null, 'private', 'CALLOUT_FAILED');
  }
  @IsTest
  static void oversized() {
    failure(200, 'x'.repeat(262145), 'RESPONSE_TOO_LARGE');
  }
}
