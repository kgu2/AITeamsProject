public with sharing class AIGitHubClient {
  public static final Integer MAX_BYTES = 262144;
  public class Failure {
    public String code;
    public String message;
  }
  public class Rate {
    public Integer remaining;
    public Long reset;
    public Integer retryAfter;
    public Integer used;
  }
  public virtual class Response {
    public Integer statusCode;
    public String artifactLocation;
    public Rate quota = new Rate();
    public Failure error;
    public void fail(String code, String message) {
      error = new Failure();
      error.code = code;
      error.message = message;
    }
  }

  private static String encode(String value) {
    return EncodingUtil.urlEncode(value, 'UTF-8')
      .replace('+', '%20')
      .replace('*', '%2A');
  }
  private static Integer numberHeader(HttpResponse res, String key) {
    String value = res.getHeader(key);
    return value != null && Pattern.matches('[0-9]{1,9}', value)
      ? Integer.valueOf(value)
      : null;
  }

  // Accept only GitHub resource segments. No raw URL, method, headers or request body.
  public static Object get(
    List<String> parts,
    Map<String, String> params,
    Type model,
    Response result
  ) {
    return send(parts, params, model, result, 'GET', null);
  }
  public static Object git(
    List<String> parts,
    String verb,
    Object payload,
    Response result
  ) {
    if (
      !AIGitPublication.authorized() ||
      !new Set<String>{ 'POST', 'PATCH', 'GET' }.contains(verb)
    )
      throw new AIChangeSet.InvalidException('PUBLICATION_REQUIRED');
    return send(parts, null, Map<String, Object>.class, result, verb, payload);
  }
  public static Object createPull(
    List<String> parts,
    AIGitPull.Request payload,
    Response result
  ) {
    if (!AIGitPull.authorized() || parts.size() != 4 || parts[3] != 'pulls')
      throw new AIChangeSet.InvalidException('ACTION_REQUIRED');
    return send(parts, null, AIGitPull.Pull.class, result, 'POST', payload);
  }
  public static Object dispatchCI(
    List<String> parts,
    AICiApi.Dispatch payload,
    Response result
  ) {
    if (
      !AICiApi.dispatching() ||
      parts.size() != 7 ||
      parts[3] != 'actions' ||
      parts[4] != 'workflows' ||
      parts[6] != 'dispatches'
    )
      throw new AIChangeSet.InvalidException('CI_DISPATCH_DENIED');
    return send(parts, null, AICiApi.Dispatched.class, result, 'POST', payload);
  }
  // Reading never uses the publishing credential, so its token can be read-only.
  @TestVisible
  private static String credential(String verb) {
    return verb != 'GET' &&
      FeatureManagement.checkPermission('AgentOps_Separate_Publishing')
      ? 'AgentOps_GitHub_Publish'
      : 'AgentOps_GitHub';
  }
  private static Object send(
    List<String> parts,
    Map<String, String> params,
    Type model,
    Response result,
    String verb,
    Object payload
  ) {
    if (
      parts == null ||
      parts.isEmpty() ||
      parts.size() > 70 ||
      !new Set<String>{ 'repos', 'user', 'rate_limit' }.contains(parts[0]) ||
      model == null ||
      (params != null &&
      params.size() > 5)
    ) {
      result.fail('INVALID_INPUT', 'Invalid resource.');
      return null;
    }
    String endpoint = 'callout:' + credential(verb);
    for (String part : parts) {
      if (
        String.isBlank(part) ||
        part.length() > 1024 ||
        part == '.' ||
        part == '..' ||
        part.contains('\\') ||
        part.contains('://') ||
        endpoint.length() > 4096
      ) {
        result.fail('INVALID_INPUT', 'Invalid path segment.');
        return null;
      }
      endpoint += '/' + encode(part);
    }
    String sep = '?';
    if (params != null)
      for (String key : params.keySet()) {
        String value = params.get(key);
        if (
          !new Set<String>{
              'head',
              'base',
              'state',
              'ref',
              'recursive',
              'branch',
              'event',
              'head_sha',
              'created',
              'page',
              'per_page'
            }
            .contains(key) ||
          String.isBlank(value) ||
          value.length() > 1024
        ) {
          result.fail('INVALID_INPUT', 'Invalid query.');
          return null;
        }
        endpoint += sep + key + '=' + encode(value);
        sep = '&';
      }
    if (endpoint.length() > 4096) {
      result.fail('INVALID_INPUT', 'Resource URL too long.');
      return null;
    }
    if (
      Limits.getCallouts() >= Limits.getLimitCallouts() ||
      Limits.getHeapSize() + 2000000 > Limits.getLimitHeapSize() ||
      Limits.getCpuTime() + 500 > Limits.getLimitCpuTime()
    ) {
      result.fail('LIMIT_REACHED', 'Insufficient transaction budget.');
      return null;
    }
    HttpRequest request = new HttpRequest();
    request.setEndpoint(endpoint);
    request.setMethod(verb);
    if (payload != null) {
      request.setHeader('Content-Type', 'application/json');
      request.setBody(JSON.serialize(payload));
    }
    request.setTimeout(10000);
    request.setHeader('Accept', 'application/vnd.github+json');
    request.setHeader('User-Agent', 'Salesforce-AgentOps');
    request.setHeader('X-GitHub-Api-Version', '2022-11-28');
    HttpResponse res;
    try {
      res = new Http().send(request);
    } catch (Exception ex) {
      String msg = ex.getMessage() ?? '';
      if (
        msg.containsIgnoreCase('timed out') || msg.containsIgnoreCase('timeout')
      )
        result.fail('TIMEOUT', 'GitHub request timed out.');
      else if (
        msg.containsIgnoreCase('maximum size') ||
        msg.containsIgnoreCase('exceeded max size')
      )
        result.fail('RESPONSE_TOO_LARGE', 'Transport limit exceeded.');
      else
        result.fail('CALLOUT_FAILED', 'GitHub callout failed.');
      return null;
    }
    Integer status = res.getStatusCode();
    result.statusCode = status;
    result.quota.remaining = numberHeader(res, 'X-RateLimit-Remaining');
    result.quota.used = numberHeader(res, 'X-RateLimit-Used');
    result.quota.retryAfter = numberHeader(res, 'Retry-After');
    String epoch = res.getHeader('X-RateLimit-Reset');
    if (epoch != null && Pattern.matches('[0-9]{1,12}', epoch))
      result.quota.reset = Long.valueOf(epoch);
    if (
      numberHeader(res, 'Content-Length') > MAX_BYTES ||
      res.getBodyAsBlob()?.size() > MAX_BYTES
    ) {
      result.fail('RESPONSE_TOO_LARGE', 'Response exceeds 256 KiB.');
      return null;
    }
    if (
      status == 302 &&
      parts.size() == 7 &&
      parts[3] == 'actions' &&
      parts[4] == 'artifacts' &&
      parts[6] == 'zip'
    ) {
      result.artifactLocation = res.getHeader('Location');
      return null;
    }
    String body = res.getBody();
    if (
      model == AICiApi.Dispatched.class &&
      (status == 204 || (status == 200 && String.isBlank(body)))
    )
      return new AICiApi.Dispatched();
    if (status != 200 && !(verb == 'POST' && status == 201)) {
      handleError(result, body);
      return null;
    }
    try {
      // Apex reserves "commit". Map the branch JSON key to Branch.head.
      if (parts.size() >= 4 && parts[3] == 'branches')
        body = body.replaceAll('"commit"\\s*:', '"head":');
      if (parts.size() >= 4 && (parts[3] == 'pulls' || parts[3] == 'actions'))
        body = body.replaceAll('"number"\\s*:', '"prNumber":');
      Object parsed = model == Map<String, Object>.class
        ? JSON.deserializeUntyped(body)
        : JSON.deserialize(body, model);
      if (parsed == null)
        result.fail('INVALID_RESPONSE', 'Empty GitHub response.');
      return parsed;
    } catch (Exception ignored) {
      result.fail(
        'INVALID_RESPONSE',
        'Malformed JSON or unexpected response shape.'
      );
      return null;
    }
  }

  private static void handleError(Response r, String body) {
    Integer code = r.statusCode;
    if (
      code == 429 ||
      (code == 403 &&
      (r.quota.remaining == 0 ||
      r.quota.retryAfter != null ||
      body?.containsIgnoreCase('rate limit') == true))
    ) {
      r.fail('RATE_LIMITED', 'GitHub rate limit exceeded.');
    } else if (code == 400)
      r.fail('BAD_REQUEST', 'Bad request.');
    else if (code == 401)
      r.fail('UNAUTHORIZED', 'Bad credentials.');
    else if (code == 403)
      r.fail('FORBIDDEN', 'Insufficient access.');
    else if (code == 404)
      r.fail('NOT_FOUND_OR_HIDDEN', 'Not found or inaccessible.');
    else if (code >= 500)
      r.fail('SERVER_ERROR', 'GitHub server error.');
    else
      r.fail('HTTP_ERROR', 'Unexpected GitHub status.');
    // Preserve only known GitHub messages. Arbitrary diagnostics can echo private inputs.
    try {
      String message = (String) ((Map<String, Object>) JSON.deserializeUntyped(
          body
        ))
        .get('message');
      if (
        new Set<String>{
            'Bad credentials',
            'Not Found',
            'Resource not accessible by personal access token',
            'Resource not accessible by integration',
            'Validation Failed',
            'Requires authentication',
            'This repository is empty.'
          }
          .contains(message)
      )
        r.error.message = message;
    } catch (Exception ignored) {
      // Non-JSON errors retain the safe status description.
    }
  }
}
