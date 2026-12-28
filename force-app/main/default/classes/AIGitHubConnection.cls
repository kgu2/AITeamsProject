public with sharing class AIGitHubConnection {
  public class Result {
    public Integer statusCode;
    public String outcome;
    public String identity;

    public Result(Integer statusCode, String outcome) {
      this.statusCode = statusCode;
      this.outcome = outcome;
    }
  }

  public static Result verifyUser() {
    return check('/user', null);
  }

  public static Result verifyRepository(String owner, String repo) {
    if (
      String.isBlank(owner) ||
      String.isBlank(repo) ||
      !Pattern.matches('[a-zA-Z0-9-]{1,100}', owner) ||
      !Pattern.matches('[a-zA-Z0-9_.-]{1,100}', repo) ||
      repo == '.' ||
      repo == '..'
    ) {
      return new Result(null, 'INVALID_REPOSITORY');
    }
    String fullName = owner + '/' + repo;
    return check('/repos/' + fullName, fullName);
  }

  private static Result check(String path, String expected) {
    HttpRequest request = new HttpRequest();
    request.setEndpoint('callout:AgentOps_GitHub' + path);
    request.setMethod('GET');
    request.setTimeout(10000);
    request.setHeader('Accept', 'application/vnd.github+json');
    request.setHeader('User-Agent', 'Salesforce-AgentOps');
    request.setHeader('X-GitHub-Api-Version', '2022-11-28');
    HttpResponse response;
    try {
      response = new Http().send(request);
    } catch (Exception ignored) {
      return new Result(null, 'CALLOUT_FAILED');
    }
    Integer code = response.getStatusCode();
    if (code == 401)
      return new Result(code, 'UNAUTHORIZED');
    if (code == 404)
      return new Result(code, 'NOT_FOUND_OR_HIDDEN');
    if (
      code == 429 ||
      (code == 403 &&
      (response.getHeader('X-RateLimit-Remaining') == '0' ||
      String.isNotBlank(response.getHeader('Retry-After')) ||
      response.getBody()?.containsIgnoreCase('rate limit') == true))
    )
      return new Result(code, 'RATE_LIMITED');
    if (code == 403)
      return new Result(code, 'FORBIDDEN');
    if (code != 200)
      return new Result(code, 'HTTP_ERROR');

    try {
      Map<String, Object> data = (Map<String, Object>) JSON.deserializeUntyped(
        response.getBody()
      );
      String name = (String) data.get(expected == null ? 'login' : 'full_name');
      if (
        String.isNotBlank(name) &&
        (expected == null
          ? Pattern.matches('[a-zA-Z0-9_-]{1,100}', name)
          : expected == name)
      ) {
        Result result = new Result(code, 'OK');
        result.identity = name;
        return result;
      }
    } catch (Exception ignored) {
      // Never return response content or parser diagnostics.
    }
    return new Result(code, 'INVALID_RESPONSE');
  }
}
