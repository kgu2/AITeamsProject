@IsTest
private class AIGitHubConnectionTest {
  private class Mock implements HttpCalloutMock {
    Integer code;
    String body;
    String path;
    Mock(Integer code, String body, String path) {
      this.code = code;
      this.body = body;
      this.path = path;
    }
    public HttpResponse respond(HttpRequest request) {
      Assert.areEqual('GET', request.getMethod());
      Assert.areEqual('callout:AgentOps_GitHub' + path, request.getEndpoint());
      Assert.areEqual(
        'application/vnd.github+json',
        request.getHeader('Accept')
      );
      Assert.areEqual('Salesforce-AgentOps', request.getHeader('User-Agent'));
      Assert.areEqual('2022-11-28', request.getHeader('X-GitHub-Api-Version'));
      if (code == null)
        throw new CalloutException('private diagnostic');
      HttpResponse response = new HttpResponse();
      response.setStatusCode(code);
      response.setBody(body);
      if (body == 'exhausted')
        response.setHeader('X-RateLimit-Remaining', '0');
      return response;
    }
  }

  @IsTest
  static void authenticatedUser() {
    Test.setMock(
      HttpCalloutMock.class,
      new Mock(200, '{"login":"octocat","email":"private"}', '/user')
    );
    AIGitHubConnection.Result result = AIGitHubConnection.verifyUser();
    Assert.areEqual('OK', result.outcome);
    Assert.areEqual('octocat', result.identity);
    Assert.isFalse(JSON.serialize(result).contains('private'));
  }

  @IsTest
  static void repository() {
    Test.setMock(
      HttpCalloutMock.class,
      new Mock(200, '{"full_name":"Org/demo"}', '/repos/org/demo')
    );
    AIGitHubConnection.Result result = AIGitHubConnection.verifyRepository(
      'org',
      'demo'
    );
    Assert.areEqual('OK', result.outcome);
    Assert.areEqual('Org/demo', result.identity);
    Assert.areEqual(
      'INVALID_REPOSITORY',
      AIGitHubConnection.verifyRepository('org', '..').outcome
    );
    Assert.areEqual(1, Limits.getCallouts());
  }

  private static void failure(Integer code, String body, String expected) {
    Test.setMock(
      HttpCalloutMock.class,
      new Mock(code, body, '/repos/org/demo')
    );
    AIGitHubConnection.Result result = AIGitHubConnection.verifyRepository(
      'org',
      'demo'
    );
    Assert.areEqual(expected, result.outcome);
    Assert.areEqual(code, result.statusCode);
    Assert.isNull(result.identity);
    Assert.isFalse(JSON.serialize(result).contains('private'));
  }

  @IsTest
  static void accessFailures() {
    failure(401, 'private', 'UNAUTHORIZED');
    failure(403, 'private', 'FORBIDDEN');
    failure(404, 'private', 'NOT_FOUND_OR_HIDDEN');
  }

  @IsTest
  static void rateLimits() {
    failure(429, 'private', 'RATE_LIMITED');
    failure(403, 'exhausted', 'RATE_LIMITED');
    failure(403, 'secondary rate limit', 'RATE_LIMITED');
  }

  @IsTest
  static void unexpectedFailures() {
    failure(null, '', 'CALLOUT_FAILED');
    failure(500, 'private', 'HTTP_ERROR');
    failure(200, 'private', 'INVALID_RESPONSE');
    failure(200, '{"full_name":"other/private"}', 'INVALID_RESPONSE');
  }
}
