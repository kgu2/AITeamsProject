@IsTest
private class AIToolTest {
  private static final String REPO = 'github_get_repository';
  private static final String SHA = 'a'.repeat(40);
  private static final String ALL = '["github_get_repository","github_list_branches","github_get_branch","github_list_directory","github_read_file","github_get_repository_tree"]';
  private class Mock implements HttpCalloutMock {
    Integer status;
    String content;
    Mock(Integer status, String content) {
      this.status = status;
      this.content = content;
    }
    public HttpResponse respond(HttpRequest req) {
      String prefix = 'callout:AgentOps_GitHub/repos/org/demo';
      Assert.areEqual('GET', req.getMethod());
      Assert.isTrue(req.getEndpoint().startsWith(prefix));
      String path = req.getEndpoint().substring(prefix.length());
      HttpResponse res = new HttpResponse();
      res.setStatusCode(status);
      if (status != 200)
        res.setBody('{"message":"untrusted diagnostic"}');
      else if (path == '')
        res.setBody('{"full_name":"org/demo","default_branch":"main"}');
      else if (path == '/branches/release%2Fv1')
        res.setBody(
          '{"name":"release/v1","commit":{"sha":"123","commit":{"tree":{"sha":"' +
            SHA +
            '"}}}}'
        );
      else if (path == '/branches?per_page=100&page=1')
        res.setBody('[{"name":"main","commit":{"sha":"123"}}]');
      else if (path == '/contents?ref=release%2Fv1')
        res.setBody('[{"path":"doc","name":"doc","type":"dir","sha":"123"}]');
      else if (path == '/contents/doc/a.txt?ref=release%2Fv1') {
        Blob data = Blob.valueOf(content);
        res.setBody(
          '{"type":"file","path":"doc/a.txt","encoding":"base64","sha":"abc","size":' +
            data.size() +
            ',"content":"' +
            EncodingUtil.base64Encode(data) +
            '"}'
        );
      } else if (path == '/git/trees/' + SHA + '?recursive=1')
        res.setBody('{"sha":"' + SHA + '","truncated":false,"tree":[]}');
      else
        Assert.fail('Unexpected request path ' + path);
      return res;
    }
  }
  @TestSetup
  static void setup() {
    insert new AI_Agent__c(
      Name = 'Reader',
      Agent_Key__c = 'reader',
      Is_Active__c = true,
      Provider__c = 'OpenAI',
      System_Prompt__c = 'Test',
      Tool_Configuration__c = ALL
    );
    AI_Project__c p = new AI_Project__c(
      Name = 'Demo',
      GitHub_Enabled__c = true,
      GitHub_Owner__c = 'org',
      GitHub_Repository__c = 'demo',
      GitHub_Target_Branch__c = 'release/v1'
    );
    insert p;
    Test.startTest();
    Test.setMock(HttpCalloutMock.class, new Mock(200, ''));
    Assert.areEqual(
      'Connected',
      AIProjectGitHubService.verify(
          p.Id,
          (String) AIProjectGitHubService.load(p.Id).get('version')
        )
        .get('status')
    );
    Test.stopTest();
  }
  private static AIToolTypes.Context context() {
    return new AIToolTypes.Context(
      [SELECT Id FROM AI_Agent__c LIMIT 1].Id,
      [SELECT Id FROM AI_Project__c LIMIT 1].Id
    );
  }
  private static AIToolTypes.Result callTool(
    AIToolTypes.Context ctx,
    String name,
    Map<String, Object> args
  ) {
    return AIToolExecutor.execute(ctx, new AIToolTypes.Request(name, args));
  }
  @IsTest
  static void discovery() {
    Id agent = context().agentId;
    Assert.areEqual(6, AIToolRegistry.authorized(agent).size());
    Assert.areEqual(6, AgentBuilderController.listTools().size());
    List<Map<String, Object>> functions = AIToolRegistry.functions(agent);
    Assert.areEqual(6, functions.size());
    Assert.isNotNull(functions[0].get('parameters'));
    update new AI_Agent__c(Id = agent, Tool_Configuration__c = '[]');
    Assert.isTrue(AIToolRegistry.functions(agent).isEmpty());
    Assert.areEqual(
      'NOT_AUTHORIZED',
      callTool(context(), REPO, new Map<String, Object>()).errorCode
    );
  }
  private static Map<String, Object> empty() {
    return new Map<String, Object>();
  }
  private static void reject(
    AIToolTypes.Context c,
    String name,
    Map<String, Object> args,
    String code
  ) {
    AIToolTypes.Result r = callTool(c, name, args);
    Assert.isFalse(r.success);
    Assert.isNull(r.output);
    Assert.areEqual(code, r.errorCode, name);
    Assert.isNotNull(r.durationMs);
  }
  @IsTest
  static void badAssignments() {
    Id agent = context().agentId;
    for (
      String raw : new List<String>{
        'bad',
        '{}',
        'null',
        '[2]',
        '["unknown"]',
        '["github_read_file","github_read_file"]',
        '["GITHUB_READ_FILE"]'
      }
    ) {
      Assert.isFalse(
        Database.update(
            new AI_Agent__c(Id = agent, Tool_Configuration__c = raw),
            false
          )
          .isSuccess(),
        raw
      );
    }
    update new AI_Agent__c(Id = agent, Tool_Configuration__c = null);
    Assert.areEqual(0, AIToolRegistry.functions(agent).size());
    update new AI_Agent__c(Id = agent, Is_Active__c = false);
    reject(context(), REPO, empty(), 'AGENT_UNAVAILABLE');
  }
  @IsTest
  static void unsafeMetadata() {
    AIToolTypes.Context c = context();
    AI_Tool__mdt row = new AI_Tool__mdt(
      DeveloperName = REPO,
      Tool_Name__c = REPO,
      Handler_Key__c = 'GITHUB',
      Category__c = 'GitHub',
      Description__c = 'Repository',
      Input_Schema__c = '{"type":"object","properties":{},"required":[],"additionalProperties":false}',
      Is_Active__c = false,
      Is_Read_Only__c = true,
      Requires_Project__c = true,
      Requires_Approval__c = false
    );
    AIToolRegistry.fixtures = new List<AI_Tool__mdt>{ row };
    AIToolRegistry.cache = null;
    reject(c, REPO, empty(), 'INACTIVE_TOOL');
    Assert.isTrue(AIToolRegistry.authorized(c.agentId).isEmpty());
    Assert.isFalse(
      Database.update(
          new AI_Agent__c(
            Id = c.agentId,
            Tool_Configuration__c = '["github_get_repository"]'
          ),
          false
        )
        .isSuccess()
    );
    row.Is_Active__c = true;
    row.Requires_Approval__c = true;
    reject(c, REPO, empty(), 'APPROVAL_REQUIRED');
    row.Requires_Approval__c = false;
    row.Is_Read_Only__c = false;
    reject(c, REPO, empty(), 'WRITE_DENIED');
    row.Handler_Key__c = 'System';
    reject(c, REPO, empty(), 'UNSUPPORTED_HANDLER');
    row.Handler_Key__c = 'GITHUB';
    row.Input_Schema__c = '{"type":"object","properties":{},"required":[],"additionalProperties":true}';
    reject(c, REPO, empty(), 'INVALID_METADATA');
    row.Input_Schema__c = '{';
    reject(c, REPO, empty(), 'INVALID_METADATA');
    row.Description__c = null;
    reject(c, REPO, empty(), 'INVALID_METADATA');
    AIToolRegistry.fixtures.add(row);
    AIToolRegistry.cache = null;
    reject(c, REPO, empty(), 'DUPLICATE_TOOL');
    Assert.areEqual(0, Limits.getCallouts());
  }
  @IsTest
  static void invalidArguments() {
    AIToolTypes.Context c = context();
    reject(c, 'github_write', empty(), 'UNKNOWN_TOOL');
    reject(c, 'http://host', empty(), 'INVALID_REQUEST');
    reject(
      c,
      REPO,
      new Map<String, Object>{ 'owner' => 'other' },
      'INVALID_ARGUMENTS'
    );
    reject(c, 'github_read_file', empty(), 'INVALID_ARGUMENTS');
    reject(
      c,
      'github_read_file',
      new Map<String, Object>{ 'path' => 'https://example.org' },
      'INVALID_ARGUMENTS'
    );
    reject(
      c,
      'github_list_directory',
      new Map<String, Object>{ 'path' => '../x' },
      'INVALID_ARGUMENTS'
    );
    reject(
      c,
      'github_get_branch',
      new Map<String, Object>{ 'branch' => 'Release/v1' },
      'BRANCH_DENIED'
    );
    reject(
      c,
      'github_get_repository_tree',
      new Map<String, Object>{ 'recursive' => 'true' },
      'INVALID_ARGUMENTS'
    );
    reject(
      c,
      'github_list_directory',
      new Map<String, Object>{ 'ref' => 'main' },
      'INVALID_ARGUMENTS'
    );
    reject(
      c,
      'github_read_file',
      new Map<String, Object>{ 'path' => false },
      'INVALID_ARGUMENTS'
    );
    reject(c, REPO, empty(), 'LIMIT_REACHED');
    Assert.areEqual(0, Limits.getCallouts());
  }
  @IsTest
  static void untrustedContext() {
    AIToolTypes.Context c = context();
    reject(null, REPO, empty(), 'MISSING_AGENT');
    reject(
      new AIToolTypes.Context(c.agentId, null),
      REPO,
      empty(),
      'MISSING_PROJECT'
    );
    reject(
      new AIToolTypes.Context(c.projectId, c.projectId),
      REPO,
      empty(),
      'INVALID_AGENT'
    );
    reject(
      new AIToolTypes.Context(c.agentId, c.agentId),
      REPO,
      empty(),
      'CONTEXT_MISMATCH'
    );
    c.runId = c.agentId;
    reject(c, REPO, empty(), 'CONTEXT_MISMATCH');
    c.runId = null;
    c.stepRunId = c.projectId;
    reject(c, REPO, empty(), 'CONTEXT_MISMATCH');
    c.stepRunId = null;
    c.requirementId = c.agentId;
    reject(c, REPO, empty(), 'CONTEXT_MISMATCH');
    c.requirementId = null;
    update new AI_Project__c(Id = c.projectId, GitHub_Enabled__c = false);
    reject(c, REPO, empty(), 'PROJECT_UNAVAILABLE');
    Assert.areEqual(0, Limits.getCallouts());
  }
  @IsTest
  static void reads() {
    AIToolTypes.Context c = context();
    Test.startTest();
    Test.setMock(HttpCalloutMock.class, new Mock(200, 'hello'));
    for (String name : AIToolRegistry.assignments(c.agentId)) {
      Map<String, Object> args = empty();
      if (name == 'github_get_repository_tree')
        args.put('recursive', true);
      if (name == 'github_read_file')
        args.put('path', 'doc/a.txt');
      AIToolTypes.Result r = callTool(c, name, args);
      Assert.isTrue(r.success, name + ' ' + r.errorCode);
      Assert.areEqual(name, r.toolName);
      Assert.isNotNull(r.output);
      Assert.isFalse(r.truncated);
      if (name == 'github_read_file')
        Assert.areEqual(
          'hello',
          ((AIGitHubService.FileContent) r.output).content
        );
    }
    Assert.areEqual(7, Limits.getCallouts());
    Test.stopTest();
  }
  @IsTest
  static void externalFailures() {
    AIToolTypes.Context c = context();
    Test.startTest();
    Test.setMock(HttpCalloutMock.class, new Mock(429, ''));
    AIToolTypes.Result r = callTool(c, REPO, empty());
    Assert.areEqual('RATE_LIMITED', r.errorCode);
    Assert.isTrue(r.retryable);
    Assert.isFalse(r.message.contains('diagnostic'));
    Test.setMock(HttpCalloutMock.class, new Mock(403, ''));
    reject(c, REPO, empty(), 'FORBIDDEN');
    Test.setMock(HttpCalloutMock.class, new Mock(503, ''));
    reject(c, 'github_get_repository_tree', empty(), 'SERVER_ERROR');
    Test.stopTest();
  }
  @IsTest
  static void bounds() {
    AIToolTypes.Context c = context();
    Map<String, Object> args = new Map<String, Object>{ 'path' => 'doc/a.txt' };
    Test.startTest();
    Test.setMock(HttpCalloutMock.class, new Mock(200, 'a'.repeat(9000)));
    AIToolTypes.Result r = callTool(c, 'github_read_file', args);
    Assert.isTrue(r.truncated);
    Assert.areEqual(
      8000,
      ((AIGitHubService.FileContent) r.output).content.length()
    );
    Test.setMock(HttpCalloutMock.class, new Mock(200, 'password=example'));
    reject(c, 'github_read_file', args, 'SENSITIVE_OUTPUT');
    Test.stopTest();
  }
}
