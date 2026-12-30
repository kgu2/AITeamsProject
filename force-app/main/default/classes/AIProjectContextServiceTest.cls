@IsTest
private class AIProjectContextServiceTest {
  private static final String SHA = '0123456789abcdef0123456789abcdef01234567';
  private class Mock implements HttpCalloutMock {
    String scenario;
    Mock(String scenario) {
      this.scenario = scenario;
    }
    public HttpResponse respond(HttpRequest req) {
      Assert.areEqual('GET', req.getMethod());
      String base = 'callout:AgentOps_GitHub/repos/org/demo';
      String url = req.getEndpoint();
      HttpResponse res = new HttpResponse();
      Integer code = 200;
      String body;
      if (url == base) {
        if (scenario == 'repo')
          code = 404;
        body = '{"full_name":"org/demo","default_branch":"main"}';
      } else if (url == base + '/branches/release%2Fx') {
        if (scenario == 'repo' || scenario == 'branch')
          code = 404;
        body =
          '{"name":"release/x","commit":{"sha":"' +
          (scenario == 'badSha' ? 'main' : SHA) +
          '"}}';
      } else if (url == base + '/contents?ref=' + SHA) {
        Assert.isTrue(scenario == 'missing' || scenario == 'hidden');
        if (scenario == 'hidden')
          code = 403;
        body = '[{"path":"README.md","name":"README.md","type":"file","sha":"abc"}]';
      } else {
        Assert.areEqual(base + '/contents/AGENTS.md?ref=' + SHA, url);
        body = '{"path":"AGENTS.md","type":"file","sha":"abc","size":5,"encoding":"base64","content":"aGVs\\nbG8="}';
        if (scenario == 'missing' || scenario == 'hidden')
          code = 404;
        if (scenario == 'auth')
          code = 401;
        if (scenario == 'rate') {
          code = 403;
          res.setHeader('X-RateLimit-Remaining', '0');
        }
        if (scenario == 'large')
          body = body.replace(':5', ':65537');
        if (scenario == 'encoding')
          body = body.replace('base64', 'none');
        if (scenario == 'unexpected')
          body = 'private diagnostics';
      }
      res.setStatusCode(code);
      res.setBody(code == 200 ? body : '{"message":"private diagnostics"}');
      return res;
    }
  }
  private static Id project() {
    return [SELECT Id FROM AI_Project__c WHERE Name = 'Configured' LIMIT 1].Id;
  }
  @TestSetup
  static void setup() {
    insert new AI_Project__c(
      Name = 'Configured',
      GitHub_Enabled__c = true,
      GitHub_Owner__c = 'org',
      GitHub_Repository__c = 'demo',
      GitHub_Target_Branch__c = 'release/x'
    );
    Id key = project();
    Test.startTest();
    Test.setMock(HttpCalloutMock.class, new Mock('verify'));
    Map<String,Object> verified = AIProjectGitHubService.verify(
      key,
      (String) AIProjectGitHubService.load(key).get('version')
    );
    Test.stopTest();
    Assert.areEqual(null, verified.get('error'));
  }
  private static AIProjectContextService.Result check(
    String scenario,
    String expected
  ) {
    Test.setMock(HttpCalloutMock.class, new Mock(scenario));
    Id key = project();
    AIProjectContextService.Result r = AIProjectContextService.retrieve(key);
    Assert.areEqual(expected, r.status, scenario);
    Assert.areEqual(key, r.projectId);
    Assert.areEqual('org', r.owner);
    Assert.areEqual('demo', r.repository);
    Assert.areEqual('release/x', r.branch);
    Assert.areEqual('AGENTS.md', r.instructionPath);
    Assert.areEqual(
      expected == 'SUCCESS' ? 'hello' : null,
      r.instructionContent
    );
    Assert.areEqual(scenario == 'missing' ? 1 : 0, r.warnings.size());
    Assert.isFalse(JSON.serialize(r).contains('private diagnostics'));
    return r;
  }
  @IsTest
  static void pinnedRead() {
    Assert.areEqual(SHA, check('ok', 'SUCCESS').commitSha);
  }
  @IsTest
  static void optionalFile() {
    Assert.areEqual(SHA, check('missing', 'MISSING_INSTRUCTIONS').commitSha);
    check('hidden', 'FORBIDDEN');
  }
  @IsTest
  static void configuration() {
    AI_Project__c p = new AI_Project__c(Name = 'Empty');
    insert p;
    Assert.areEqual(
      'CONFIGURATION_REQUIRED',
      AIProjectContextService.retrieve(p.Id).status
    );
    Assert.areEqual(
      'PROJECT_UNAVAILABLE',
      AIProjectContextService.retrieve(null).status
    );
    Assert.areEqual(0, Limits.getCallouts());
  }
  @IsTest
  static void resolution() {
    check('repo', 'REPOSITORY_NOT_FOUND_OR_HIDDEN');
    check('branch', 'INVALID_BRANCH');
    check('badSha', 'INTEGRATION_FAILURE');
  }
  @IsTest
  static void accessErrors() {
    check('auth', 'UNAUTHORIZED');
    check('rate', 'RATE_LIMITED');
  }
  @IsTest
  static void invalidFiles() {
    check('large', 'FILE_TOO_LARGE');
    check('encoding', 'UNSUPPORTED_ENCODING');
    check('unexpected', 'INTEGRATION_FAILURE');
  }
}
