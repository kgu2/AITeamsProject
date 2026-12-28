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
    return adapt(AIGitHubService.getAuthenticatedUser());
  }
  public static Result verifyRepository(String owner, String repo) {
    return adapt(AIGitHubService.getRepository(owner, repo));
  }
  private static Result adapt(AIGitHubService.Result response) {
    String code = response.error?.code;
    if (code == 'INVALID_INPUT')
      code = 'INVALID_REPOSITORY';
    if (code == 'TIMEOUT' || code == 'LIMIT_REACHED')
      code = 'CALLOUT_FAILED';
    if (code == 'BAD_REQUEST' || code == 'SERVER_ERROR')
      code = 'HTTP_ERROR';
    Result value = new Result(response.statusCode, code ?? 'OK');
    value.identity = response.account?.login ?? response.repository?.full_name;
    return value;
  }
}
