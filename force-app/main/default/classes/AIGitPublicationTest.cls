@IsTest
private class AIGitPublicationTest {
  static final String BASE = 'a'.repeat(40),
    TREE = 'b'.repeat(40),
    NEW_TREE = 'c'.repeat(40),
    REV = 'd'.repeat(40),
    OLD = 'e'.repeat(40);
  static String proposal() {
    return '{"schemaVersion":"1","changeSetId":"demo","summary":"Example","tests":"Inspect","limitations":"None","commitMessage":"Update docs","files":[{"operation":"CREATE","path":"new.md","content":"new"},{"operation":"UPDATE","path":"edit.md","content":"updated","originalSha":"' +
      OLD +
      '"},{"operation":"DELETE","path":"remove.md","originalSha":"' +
      OLD +
      '"}]}';
  }
  private class Mock implements HttpCalloutMock {
    String current, scenario;
    Integer patches = 0, commits = 0;
    public HttpResponse respond(HttpRequest req) {
      String path = req.getEndpoint(), verb = req.getMethod();
      HttpResponse res = new HttpResponse();
      res.setStatusCode(verb == 'POST' ? 201 : 200);
      String body;
      if (path.startsWith('callout:OpenAI')) {
        body =
          '{"id":"mock","model":"resolved","status":"completed","usage":{"input_tokens":10,"output_tokens":5,"total_tokens":15},"output":[{"type":"message","content":[{"type":"output_text","text":' +
          JSON.serialize(proposal()) +
          '}]}]}';
      } else if (path.endsWith('/repos/org/demo')) {
        body = '{"id":14,"full_name":"org/demo","default_branch":"main"}';
      } else if (path.endsWith('/branches/main')) {
        body =
          '{"name":"main","commit":{"sha":"' +
          (scenario == 'advanced' ? REV : BASE) +
          '","commit":{"tree":{"sha":"' +
          TREE +
          '"}}}}';
      } else if (path.contains('/git/trees/')) {
        body =
          '{"sha":"' +
          TREE +
          '","truncated":false,"tree":[{"path":"edit.md","type":"blob","mode":"100644","size":3,"sha":"' +
          OLD +
          '"},{"path":"remove.md","type":"blob","mode":"100644","size":3,"sha":"' +
          OLD +
          '"}]}';
      } else if (path.contains('/contents/')) {
        body =
          '{"type":"file","path":"' +
          path.substringAfter('/contents/').substringBefore('?') +
          '","size":3,"encoding":"base64","content":"b2xk","sha":"' +
          OLD +
          '"}';
      } else if (path.contains('/git/ref/heads/agentops/')) {
        if (scenario == 'rate') {
          res.setStatusCode(429);
          body = '{}';
        } else if (current == null) {
          res.setStatusCode(404);
          body = '{}';
        } else
          body =
            '{"ref":"refs/heads/' +
            path.substringAfter('/heads/') +
            '","object":{"sha":"' +
            current +
            '"}}';
      } else if (path.endsWith('/git/refs')) {
        Assert.isNull(current);
        Assert.isTrue(req.getBody().contains(BASE));
        current = BASE;
        body =
          '{"ref":' +
          JSON.serialize(
            ((Map<String, Object>) JSON.deserializeUntyped(req.getBody()))
              .get('ref')
          ) +
          ',"object":{"sha":"' +
          BASE +
          '"}}';
      } else if (path.endsWith('/git/blobs')) {
        Assert.isTrue(req.getBody().contains('base64'));
        body = '{"sha":"' + NEW_TREE + '"}';
      } else if (path.endsWith('/git/trees')) {
        Assert.isTrue(req.getBody().contains('"base_tree":"' + TREE + '"'));
        Assert.isTrue(req.getBody().contains('"sha":null'));
        Assert.isTrue(req.getBody().contains('remove.md'));
        body = '{"sha":"' + NEW_TREE + '"}';
      } else if (path.endsWith('/git/commits')) {
        commits++;
        Assert.isTrue(req.getBody().contains('"parents":["' + BASE + '"]'));
        body = '{"sha":"' + REV + '"}';
      } else if (path.endsWith('/git/commits/' + REV)) {
        body =
          '{"sha":"' +
          REV +
          '","tree":{"sha":"' +
          NEW_TREE +
          '"},"parents":[{"sha":"' +
          BASE +
          '"}]}';
      } else if (path.contains('/git/refs/heads/agentops/')) {
        Assert.areEqual('PATCH', verb);
        Assert.isTrue(req.getBody().contains('"force":false'));
        Assert.isTrue(req.getBody().contains(REV));
        current = REV;
        patches++;
        if (scenario == 'timeout')
          throw new CalloutException('timeout');
        body = '{}';
      } else if (path.contains('/compare/')) {
        body = '{"ahead_by":1,"files":[{"filename":"new.md"},{"filename":"edit.md"},{"filename":"remove.md"}]}';
      } else
        Assert.fail(path);
      res.setBody(body);
      return res;
    }
  }
  private static String step(Id run) {
    AI_Step_Run__c claim = AIWorkflowDispatcher.attempt(
      AIRunService.state(run).Active_Execution_Key__c
    );
    return AIRunService.executeClaim(
      run,
      claim.Execution_Key__c,
      claim.Execution_Token__c,
      run
    );
  }
  @future(callout=true)
  private static void generate(Id run) {
    AIWorkflowDispatcher.simulate = true;
    Test.setMock(HttpCalloutMock.class, new Mock());
    Assert.areEqual('In Progress', step(run));
    AIWorkflowDispatcher.claim(run, run);
    Assert.areEqual('Waiting for Approval', step(run));
  }
  @TestSetup
  static void seed() {
    AIWorkflowTest.grant();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert new AI_Agent__c(
        Name = 'Dev',
        Agent_Key__c = 'developer',
        Agent_Role__c = 'Developer',
        Provider__c = 'OpenAI',
        Is_Active__c = true,
        System_Prompt__c = '[AgentOps ChangeSet v1] Propose changes',
        Tool_Configuration__c = '["github_read_file"]'
      );
      AI_Workflow__c w = AIWorkflowTest.draft();
      w.Definition_JSON__c = '{"schemaVersion":1,"startNode":"start","nodes":[{"id":"start","type":"start","transitions":{"success":"dev"}},{"id":"dev","type":"agent","agentKey":"developer","transitions":{"success":"review","failure":"failed"}},{"id":"review","type":"approval","label":"Code review","config":{"assignment":"runInitiator","instructions":"Check code","allowRevision":true,"revisionTargetNodeId":"dev"},"transitions":{"approved":"done"}},{"id":"done","type":"end","outcome":"Completed"},{"id":"failed","type":"end","outcome":"Failed"}]}';
      insert w;
      Assert.isTrue(AIWorkflowService.publish(w.Id).isValid);
      AI_Project__c p = new AI_Project__c(
        Name = 'Demo',
        GitHub_Enabled__c = true,
        GitHub_Owner__c = 'org',
        GitHub_Repository__c = 'demo'
      );
      insert p;
      Test.setMock(HttpCalloutMock.class, new Mock());
      AIProjectGitHubService.verify(
        p.Id,
        (String) AIProjectGitHubService.load(p.Id).get('version')
      );
      AI_Requirement__c q = new AI_Requirement__c(
        Name = 'Proposal',
        Description__c = 'Docs',
        Project__c = p.Id,
        Workflow__c = w.Id
      );
      insert q;
      Id run = AIRunService.initialize(q.Id);
      AIWorkflowDispatcher.simulate = true;
      AIWorkflowDispatcher.start(run);
      AIWorkflowDispatcher.claim(run, run);
      step(run);
      AIWorkflowDispatcher.claim(run, run);
      Test.startTest();
      Assert.areEqual('In Progress', step(run));
      generate(run);
      Test.stopTest();
    }
  }
  private static AI_Approval__c gate() {
    AIWorkflowDispatcher.simulate = true;
    return [SELECT Id, Run__c, Git_State__c FROM AI_Approval__c LIMIT 1];
  }
  private static AIGitPublication.State saved() {
    return (AIGitPublication.State) JSON.deserialize(
      gate().Git_State__c,
      AIGitPublication.State.class
    );
  }
  private static Id approve() {
    AI_Approval__c row = gate();
    AIApprovalService.approve(row.Id, 'Reviewed');
    AIWorkflowDispatcher.claim(row.Run__c, row.Run__c);
    Assert.areEqual('Completed', step(row.Run__c));
    return row.Id;
  }
  private static void denied(Id key) {
    try {
      AIGitPublication.start(key, false);
      Assert.fail('Expected denial');
    } catch (AIChangeSet.InvalidException expected) {
    }
  }
  @IsTest
  static void pendingAndRejected() {
    AI_Approval__c row = gate();
    Assert.isTrue(AIApprovalController.publication(row.Id).contains('edit.md'));
    denied(row.Id);
    AIApprovalService.reject(row.Id, 'Unsafe');
    denied(row.Id);
  }
  @IsTest
  static void superseded() {
    AI_Approval__c row = gate();
    AIApprovalService.requestChanges(row.Id, 'Revise');
    denied(row.Id);
  }
  @IsTest
  static void replaced() {
    Id key = approve();
    Id version = saved().version;
    Id doc = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :version]
    .ContentDocumentId;
    insert new ContentVersion(
      ContentDocumentId = doc,
      Title = 'Different',
      PathOnClient = 'changed.txt',
      VersionData = Blob.valueOf('changed')
    );
    denied(key);
  }
  @IsTest
  static void cancelled() {
    Id key = approve();
    AIGitPublication.start(key, true);
    denied(key);
  }
  @IsTest
  static void projectChanged() {
    Id key = approve();
    update new AI_Project__c(
      Id = saved().snap.projectId,
      GitHub_Enabled__c = false
    );
    denied(key);
  }
  @IsTest
  static void treeConflicts() {
    Test.setMock(HttpCalloutMock.class, new Mock());
    AIToolLoop.Snapshot snap = saved().snap;
    for (
      String raw : new List<String>{
        proposal()
          .replace('new.md', 'remove.md')
          .replace(
            '"path":"remove.md","originalSha"',
            '"path":"gone.md","originalSha"'
          ),
        proposal().replace('edit.md', 'absent.md'),
        proposal().replace('remove.md', 'missing.md'),
        proposal().replace(OLD, REV)
      }
    ) {
      Boolean blocked = false;
      try {
        AIChangeSet.parse(raw).capture(snap);
      } catch (AIChangeSet.InvalidException expected) {
        blocked = true;
      }
      Assert.isTrue(blocked);
    }
  }
  @IsTest
  static void unexpectedHead() {
    Id key = approve();
    Mock mock = new Mock();
    Test.setMock(HttpCalloutMock.class, mock);
    Test.startTest();
    AIGitPublication.start(key, false);
    Assert.areEqual('Build', tick(key).phase);
    mock.current = REV;
    Assert.areEqual('UNEXPECTED_BRANCH_HEAD', tick(key).error);
    Assert.areEqual(0, mock.commits);
    Test.stopTest();
  }
  @IsTest
  static void protectedBinding() {
    AI_Approval__c row = gate();
    row.Git_State__c = '{}';
    Assert.isFalse(Database.update(row, false).isSuccess());
  }
  private static AIGitPublication.State tick(Id key) {
    new AIGitPublication(key).runJob(saved().job);
    return saved();
  }
  @IsTest
  static void publish() {
    Id key = approve();
    Mock mock = new Mock();
    Test.setMock(HttpCalloutMock.class, mock);
    AIGitPublication.start(key, false);
    denied(key);
    Id stale = saved().job;
    AIGitPublication.State s = tick(key);
    Assert.areEqual('Build', s.phase, s.error);
    new AIGitPublication(key).runJob(stale);
    Test.startTest();
    s = tick(key);
    Assert.areEqual('Publish', s.phase, s.error);
    mock.scenario = 'timeout';
    s = tick(key);
    Assert.areEqual('TIMEOUT', s.error);
    AIGitPublication.start(key, false);
    s = tick(key);
    Assert.areEqual('Verified', s.phase, s.error);
    Assert.areEqual(1, mock.patches);
    Assert.areEqual(1, mock.commits);
    denied(key);
    Test.stopTest();
  }
  @IsTest
  static void conflicts() {
    Id key = approve();
    Mock mock = new Mock();
    Test.setMock(HttpCalloutMock.class, mock);
    Test.startTest();
    mock.current = BASE;
    AIGitPublication.start(key, false);
    Assert.areEqual('BRANCH_EXISTS_START_NEW_RUN', tick(key).error);
    mock.current = null;
    mock.scenario = 'advanced';
    AIGitPublication.start(key, false);
    Assert.areEqual('BASE_ADVANCED_REFRESH_PROPOSAL', tick(key).error);
    mock.scenario = 'rate';
    AIGitPublication.start(key, false);
    Assert.areEqual('RATE_LIMITED', tick(key).error);
    Test.stopTest();
  }
}
