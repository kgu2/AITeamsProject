@IsTest
private class AIToolLoopTest {
  private static final String SHA = 'a'.repeat(40), TREE = 'b'.repeat(40);
  private class Mock implements HttpCalloutMock {
    String scenario;
    Integer models = 0;
    // The first proposal is unusable and the second one is complete.
    Boolean second = false;
    Mock(String mode) {
      second = mode == 'secondDocs';
      scenario = second ? 'newDocs' : mode;
    }
    public HttpResponse respond(HttpRequest req) {
      HttpResponse res = new HttpResponse();
      res.setStatusCode(200);
      String path = req.getEndpoint();
      if (path.startsWith('callout:OpenAI')) {
        models++;
        String payload = req.getBody();
        if (second)
          Assert.areEqual(
            models > 2,
            payload.contains('previous proposal was refused') &&
            payload.contains('Refused proposal (untrusted data)')
          );
        if (scenario == 'newDocs') {
          Assert.isTrue(payload.contains('read_file'));
          Assert.isFalse(payload.contains('github_read_file'));
          // The inspection round must not leave a ban that outlives it.
          Assert.isFalse(payload.contains('Do not propose changes'));
          Assert.areEqual(
            models == 1,
            payload.contains('"tool_choice":"required"')
          );
          Assert.areEqual(
            models > 1,
            payload.contains('the change set is requested now')
          );
        } else
          Assert.isTrue(payload.contains('github_read_file'));
        Assert.isTrue(payload.contains('"store":false'));
        // The changing budget text is last, so the beginning can be reused.
        Map<String, Object> sent = (Map<String, Object>) JSON.deserializeUntyped(
          payload
        );
        List<Object> sentItems = (List<Object>) sent.get('input');
        Assert.areEqual(
          'developer',
          ((Map<String, Object>) sentItems[sentItems.size() - 1]).get('role')
        );
        Assert.isFalse(
          ((String) sent.get('instructions')).contains('calls left')
        );
        if (scenario == 'notes' && models == 2) {
          Assert.areEqual(1, payload.countMatches('Project convention'));
          Assert.isTrue(payload.contains('cached'));
        }
        if (scenario == 'explore') {
          Assert.isTrue(payload.contains('Project convention'));
          Assert.isTrue(payload.contains(SHA));
          if (models == 2)
            Assert.isTrue(
              payload.contains('call_1_0') && payload.contains('README.md')
            );
          if (models == 3)
            Assert.isTrue(
              payload.contains('call_2_0') && payload.contains('sample text')
            );
        }
        if (scenario == 'outage' && models <= 2) {
          res.setStatusCode(models == 1 ? 503 : 500);
          res.setBody('private');
          return res;
        }
        if (scenario == 'shared')
          Assert.isTrue(
            payload.contains('already read in this run') &&
              payload.contains('sample text') &&
              payload.contains('docs/a.md')
          );
        if (scenario == 'throttle' && models == 1) {
          res.setStatusCode(429);
          res.setHeader('Retry-After', '90');
          res.setBody('{}');
          return res;
        }
        if (scenario == 'six' && models == 1)
          Assert.isTrue(
            payload.contains('11 calls left in this step. Request at most 10')
          );
        if (scenario == 'overflow' && models == 2) {
          Assert.isTrue(payload.contains('"tool_choice":"none"'));
          Assert.isTrue(payload.contains('TOOL_BUDGET_EXCEEDED'));
        }
        if (scenario == 'api') {
          res.setStatusCode(500);
          res.setBody('private');
          return res;
        }
        if (scenario == 'incomplete') {
          res.setBody('{"status":"incomplete"}');
          return res;
        }
        List<Object> items = new List<Object>();
        if (
          (models == 1 ||
          scenario == 'repeat' ||
          (scenario == 'explore' &&
          models <= 3)) &&
          scenario != 'final' &&
          scenario != 'missing'
        ) {
          items.add(
            new Map<String, Object>{
              'type' => 'reasoning',
              'encrypted_content' => 'opaque',
              'summary' => new List<Object>()
            }
          );
          Integer count = new Map<String, Integer>{
              'multi' => 2,
              'shared' => 2,
              'many' => 16,
              'six' => 6,
              'overflow' => 6,
              'eleven' => 11
            }
            .get(scenario) ?? 1;
          for (Integer i = 0; i < count; i++) {
            if (scenario == 'explore') {
              items.add(
                new Map<String, Object>{
                  'type' => 'function_call',
                  'call_id' => 'call_' +
                  models +
                  '_0',
                  'name' => models == 1
                    ? 'list_files'
                    : models == 2 ? 'read_file' : 'search_code',
                  'arguments' => models == 1
                    ? '{}'
                    : models == 2
                        ? '{"path":"README.md"}'
                        : '{"query":"sample","path":"/"}'
                }
              );
              continue;
            }
            if (
              scenario == 'six' ||
              scenario == 'overflow' ||
              scenario == 'eleven'
            ) {
              items.add(
                new Map<String, Object>{
                  'type' => 'function_call',
                  'name' => 'github_read_file',
                  'call_id' => 'file_' + i,
                  'arguments' => JSON.serialize(
                    new Map<String, String>{ 'path' => 'file' + i + '.cls' }
                  )
                }
              );
              continue;
            }
            String name = i > 0
              ? (scenario == 'shared'
                  ? 'list_files'
                  : 'github_get_repository_tree')
              : scenario == 'denied'
                  ? 'github_get_repository'
                  : 'github_read_file';
            if (scenario == 'newDocs')
              name = 'read_file';
            items.add(
              new Map<String, Object>{
                'type' => 'function_call',
                'name' => name,
                'call_id' => scenario == 'badId'
                  ? ''
                  : 'call_' + models + '_' + i,
                'arguments' => i > 0
                  ? '{}'
                  : scenario == 'invalid'
                      ? 'bad'
                      : scenario == 'secret'
                          ? '{"path":".env"}'
                          : scenario == 'notes'
                              ? '{"path":"AGENTS.md"}'
                              : '{"path":"README.md"}'
              }
            );
          }
        } else {
          if (models > 1 && (scenario == 'six' || scenario == 'overflow')) {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(
              payload
            );
            Set<String> replied = new Set<String>();
            for (Object raw : (List<Object>) body.get('input')) {
              Map<String, Object> item = (Map<String, Object>) raw;
              if (item.get('type') == 'function_call_output')
                Assert.isTrue(replied.add((String) item.get('call_id')));
            }
            Assert.areEqual(6, replied.size());
            for (Integer i = 0; i < 6; i++)
              Assert.isTrue(replied.contains('file_' + i));
          } else if (
            models > 1 &&
            scenario != 'throttle' &&
            scenario != 'outage'
          ) {
            Assert.isTrue(
              payload.contains('"function_call_output"') &&
                payload.contains('call_1_0') &&
                payload.contains('opaque')
            );
            if (scenario == 'multi')
              Assert.isTrue(
                payload.contains('call_1_1') && payload.contains('sample text')
              );
          }
          items.add(
            new Map<String, Object>{
              'type' => 'message',
              'content' => new List<Object>{
                new Map<String, Object>{
                  'type' => 'output_text',
                  'text' => scenario == 'blockedDocs'
                    ? '{"files":null,"limitations":"CONFLICTING_SCOPE"}'
                    : second && models == 2
                        ? '{"files":null,"limitations":"MISSING_DETAILS"}'
                        : scenario == 'newDocs'
                            ? JSON.serialize(
                                new Map<String, Object>{
                                  'schemaVersion' => '1',
                                  'changeSetId' => 'doc',
                                  'summary' => 'New documentation',
                                  'tests' => 'Read the file',
                                  'limitations' => 'None',
                                  'commitMessage' => 'Add docs',
                                  'files' => new List<Object>{
                                    new Map<String, Object>{
                                      'operation' => 'CREATE',
                                      'path' => 'docs/check.md',
                                      'originalSha' => null,
                                      'content' => 'Check.\n'
                                    }
                                  }
                                }
                              )
                            : 'See README.md'
                }
              }
            }
          );
        }
        res.setBody(
          JSON.serialize(
            new Map<String, Object>{
              'status' => 'completed',
              'id' => 'resp',
              'model' => 'mock',
              'output' => items,
              'usage' => new Map<String, Object>{
                'input_tokens' => 50,
                'output_tokens' => 10,
                'total_tokens' => 60,
                'input_tokens_details' => new Map<String, Integer>{
                  'cached_tokens' => models == 1 ? 0 : 40
                }
              }
            }
          )
        );
      } else if (path.endsWith('/repos/org/demo'))
        res.setBody('{"id":12,"full_name":"org/demo","default_branch":"main"}');
      else if (path.endsWith('/branches/main'))
        res.setBody(
          '{"name":"main","commit":{"sha":"' +
            (scenario == 'advanced' ? 'd'.repeat(40) : SHA) +
            '","commit":{"tree":{"sha":"' +
            TREE +
            '"}}}}'
        );
      else if (
        path.endsWith('/contents/AGENTS.md?ref=' + SHA) ||
        path.endsWith('/contents/AGENTS.md?ref=' + 'd'.repeat(40))
      ) {
        if (scenario == 'missing') {
          res.setStatusCode(404);
          res.setBody('{}');
        } else {
          Blob notes = Blob.valueOf(
            scenario == 'unsafe' ? 'password=example' : 'Project convention'
          );
          res.setBody(
            JSON.serialize(
              new Map<String, Object>{
                'type' => 'file',
                'path' => 'AGENTS.md',
                'sha' => 'e'.repeat(40),
                'size' => notes.size(),
                'encoding' => 'base64',
                'content' => EncodingUtil.base64Encode(notes)
              }
            )
          );
        }
      } else if (path.endsWith('/contents?ref=' + SHA))
        res.setBody(
          '[{"path":"README.md","type":"file","name":"README.md","sha":"abc"}]'
        );
      else if (path.contains('/git/trees/' + TREE))
        res.setBody(
          '{"sha":"' +
            TREE +
            '","tree":[' +
            (scenario == 'explore'
              ? '{"path":"README.md","type":"blob","sha":"abc"}'
              : '') +
            '],"truncated":false}'
        );
      else {
        if (scenario == 'six' || scenario == 'overflow') {
          Assert.isTrue(path.endsWith('?ref=' + SHA));
          String filename = path.substringAfter('/contents/')
            .substringBefore('?');
          res.setBody(
            '{"path":"' +
              filename +
              '","type":"file","size":11,"encoding":"base64","sha":"abc","content":"c2FtcGxlIHRleHQ="}'
          );
          return res;
        }
        Assert.isTrue(path.endsWith('/contents/README.md?ref=' + SHA), path);
        if (scenario == 'retry') {
          res.setStatusCode(503);
          res.setBody('private');
        } else if (scenario == 'long')
          res.setBody(
            JSON.serialize(
              new Map<String, Object>{
                'path' => 'README.md',
                'type' => 'file',
                'size' => 20000,
                'encoding' => 'base64',
                'sha' => 'f'.repeat(40),
                'content' => EncodingUtil.base64Encode(
                  Blob.valueOf('x'.repeat(20000))
                )
              }
            )
          );
        else
          res.setBody(
            '{"path":"README.md","type":"file","size":11,"encoding":"base64","sha":"' +
              'f'.repeat(40) +
              '","content":"c2FtcGxlIHRleHQ="}'
          );
      }
      return res;
    }
  }
  @TestSetup
  static void setup() {
    AIWorkflowTest.grant();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      for (
        String key : new List<String>{
          'business_analyst',
          'solution_architect'
        }
      )
        insert new AI_Agent__c(
          Name = key,
          Agent_Key__c = key,
          Is_Active__c = true,
          Provider__c = 'OpenAI',
          System_Prompt__c = 'Test',
          Tool_Configuration__c = key == 'business_analyst'
            ? '["github_read_file","github_get_repository_tree","list_files","read_file","search_code"]'
            : '["github_read_file"]'
        );
      AI_Workflow__c w = AIWorkflowTest.draft();
      insert w;
      Assert.isTrue(AIWorkflowService.publish(w.Id).isValid);
      AI_Project__c p = new AI_Project__c(
        Name = 'Demo',
        GitHub_Enabled__c = true,
        GitHub_Owner__c = 'org',
        GitHub_Repository__c = 'demo'
      );
      insert p;
      Test.startTest();
      Test.setMock(HttpCalloutMock.class, new Mock(''));
      Assert.areEqual(
        'Connected',
        AIProjectGitHubService.verify(
            p.Id,
            (String) AIProjectGitHubService.load(p.Id).get('version')
          )
          .get('status')
      );
      Test.stopTest();
      AI_Requirement__c q = new AI_Requirement__c(
        Name = 'Demo',
        Description__c = 'Explain README',
        Project__c = p.Id,
        Workflow__c = w.Id
      );
      insert q;
      Id run = AIRunService.initialize(q.Id);
      AIWorkflowDispatcher.simulate = true;
      AIWorkflowDispatcher.start(run);
      AIWorkflowDispatcher.claim(run, run);
      execute(step(run));
      AIWorkflowDispatcher.claim(run, run);
    }
  }
  private static AI_Step_Run__c step(Id run) {
    return AIWorkflowDispatcher.attempt(
      AIRunService.state(run).Active_Execution_Key__c
    );
  }
  private static void execute(AI_Step_Run__c claim) {
    AIRunService.executeClaim(
      claim.Run__c,
      claim.Execution_Key__c,
      claim.Execution_Token__c,
      (Id) claim.Async_Job_Id__c
    );
  }
  private static AIExecutionContext context(String scenario) {
    AIWorkflowDispatcher.simulate = true;
    Test.setMock(HttpCalloutMock.class, new Mock(scenario));
    AIExecutionContext c = AIExecutionContext.load(
      AIRunService.state([SELECT Id FROM AI_Run__c LIMIT 1].Id)
    );
    c.claim = step(c.runId);
    AIRunService.active = c;
    return c;
  }
  private static AINodeResult next(AIExecutionContext c) {
    AINodeResult r = AIOrchestrationEngine.evaluate(c);
    c.totalTokens += r.totalTokens;
    return r;
  }
  private static void expectPause(AIExecutionContext c) {
    AINodeResult r = next(c);
    Assert.isTrue(r.checkpoint, JSON.serialize(r.metadata) + ' ' + r.error);
  }
  private static AINodeResult docsAttempt(String scenario) {
    AIExecutionContext c = context(scenario);
    AI_Agent__c a = c.agents.get(c.workflow.getNode(c.currentNode).agentKey);
    a.Agent_Role__c = 'Developer';
    a.Output_Format__c = 'GitHub Change Set';
    if (scenario == 'newDocs' || scenario == 'secondDocs')
      a.Tool_Configuration__c = '["read_file"]';
    expectPause(c);
    expectPause(c);
    expectPause(c);
    AINodeResult result = next(c);
    if (scenario != 'newDocs') {
      Assert.isTrue(result.checkpoint, scenario);
      Assert.isTrue(c.conversation.trace().contains('Second attempt after'));
      result = next(c);
      Assert.isFalse(result.checkpoint, scenario);
    }
    if (scenario == 'blockedDocs')
      Assert.isTrue(c.conversation.trace().contains('approved file list'));
    return result;
  }
  @IsTest
  static void documentationOnly() {
    Test.startTest();
    AINodeResult result = docsAttempt('newDocs');
    Assert.isNotNull(
      result.output.proposalHash,
      JSON.serialize(result.metadata)
    );
    AIChangeSet.Artifact artifact = (AIChangeSet.Artifact) JSON.deserialize(
      result.output.text,
      AIChangeSet.Artifact.class
    );
    Assert.areEqual(1, artifact.proposal.files.size());
    Assert.areEqual('Check.\n', artifact.proposal.files[0].content);
    Test.stopTest();
  }
  @IsTest
  static void correctsAnUnusableProposalOnce() {
    Test.startTest();
    AINodeResult result = docsAttempt('secondDocs');
    Assert.isNotNull(
      result.output.proposalHash,
      JSON.serialize(result.metadata)
    );
    Test.stopTest();
  }
  @IsTest
  static void malformedResponses() {
    Test.startTest();
    AIExecutionContext c = context('badId');
    expectPause(c);
    Assert.areEqual(
      'MODEL_RESPONSE_INVALID',
      next(c).metadata.get('errorCode')
    );
    Assert.areEqual(0, c.conversation.calls);
    AINodeResult invalid = docsAttempt('badProposal');
    Assert.areEqual('INVALID_JSON', invalid.metadata.get('errorCode'));
    Assert.isNull(invalid.output.proposalHash);
    Test.stopTest();
  }
  @IsTest
  static void encryptedReasoning() {
    String lookalike = 'x_ghp_' + 'a1'.repeat(14);
    String item =
      '[{"type":"reasoning","encrypted_content":"' +
      lookalike +
      '"';
    Assert.isTrue(AIRepositoryPolicy.sensitive(item));
    Assert.isFalse(
      AIRepositoryPolicy.sensitive(
        AIToolLoop.readable(item + ',"summary":[]}]')
      )
    );
    // Readable text, other item types and unknown formats are still screened.
    for (
      String unsafe : new List<String>{
        item +
        ',"summary":[{"text":"' +
        lookalike +
        '"}]}]',
        '[{"type":"function_call","encrypted_content":"' +
        lookalike +
        '"}]',
        '{"encrypted_content":"' +
        lookalike +
        '"}',
        lookalike
      }
    )
      Assert.isTrue(
        AIRepositoryPolicy.sensitive(AIToolLoop.readable(unsafe)),
        unsafe
      );
  }
  @IsTest
  static void safeBlocker() {
    Test.startTest();
    Assert.areEqual(
      'PROPOSAL_UNAVAILABLE',
      docsAttempt('blockedDocs').metadata.get('errorCode')
    );
    Assert.isFalse(
      AIToolLoop.blocker('{"files":null,"limitations":"private content"}')
        .contains('private content')
    );
    Test.stopTest();
  }
  @IsTest
  static void proposalMustInspectFirst() {
    Test.startTest();
    AIExecutionContext c = context('final');
    AI_Agent__c agent = c.agents.get(
      c.workflow.getNode(c.currentNode).agentKey
    );
    agent.Agent_Role__c = 'Developer';
    agent.Output_Format__c = 'GitHub Change Set';
    expectPause(c);
    AINodeResult blocked = next(c);
    Assert.areEqual(
      'REPOSITORY_READ_REQUIRED',
      blocked.metadata.get('errorCode')
    );
    Assert.isNull(blocked.output.proposalHash);
    Assert.areEqual(0, c.conversation.calls);
    Test.stopTest();
  }
  @IsTest
  static void interruptedRead() {
    Test.startTest();
    AIExecutionContext c = context('one');
    execute(c.claim);
    requestRead(c.runId);
    Test.stopTest();
    AI_Step_Run__c previous = step(c.runId);
    AIWorkflowDispatcher.reconcile(
      c.runId,
      previous.Execution_Key__c,
      previous.Execution_Token__c,
      (Id) previous.Async_Job_Id__c,
      false
    );
    AI_Step_Run__c replacement = step(c.runId);
    Assert.areNotEqual(
      previous.Execution_Token__c,
      replacement.Execution_Token__c
    );
    AIExecutionContext saved = AIExecutionContext.load(
      AIRunService.state(c.runId)
    );
    Assert.areEqual(1, saved.conversation.recoveries);
    Assert.areEqual(SHA, saved.repository.commitSha);
    Assert.areEqual('e'.repeat(40), saved.repository.instructionBlobSha);
    Assert.areEqual('call_1_0', saved.conversation.pending[0].callId);
    execute(previous);
    Assert.areEqual(
      replacement.Execution_Token__c,
      step(c.runId).Execution_Token__c
    );
    AICancellationService.cancel(c.runId);
    execute(replacement);
    Assert.areEqual('Cancelled', AIRunService.state(c.runId).Status__c);
  }
  @future(callout=true)
  private static void requestRead(Id run) {
    AIWorkflowDispatcher.simulate = true;
    // Save after the model request, as a job does when its time is used up.
    AIToolLoop.workMillis = 0;
    Test.setMock(HttpCalloutMock.class, new Mock('one'));
    execute(step(run));
  }
  // Background limits apply only inside a job, so these two checks run in one.
  @IsTest
  static void wholeStepInOneJob() {
    Id run = [SELECT Id FROM AI_Run__c LIMIT 1].Id;
    Test.startTest();
    work(run);
    Test.stopTest();
    AI_Run__c row = AIRunService.state(run);
    Assert.areEqual('architect', row.Current_Node_Key__c);
    Assert.areEqual(120, row.Total_Tokens__c);
    Assert.areEqual(
      'Queued',
      step(run).Status__c,
      'The next step is claimed without a dispatch job.'
    );
  }
  @future(callout=true)
  private static void work(Id run) {
    AIWorkflowDispatcher.simulate = true;
    AIWorkflowExecutionQueueable.runningJob = run;
    Test.setMock(HttpCalloutMock.class, new Mock('multi'));
    execute(step(run));
    Assert.areEqual(6, Limits.getCallouts());
  }
  @IsTest
  static void savedReadsNeverLeadToAnUnsavedRequest() {
    Test.startTest();
    continueRules();
    Test.stopTest();
    Assert.areEqual(
      'ba',
      AIRunService.state([SELECT Id FROM AI_Run__c LIMIT 1].Id)
        .Current_Node_Key__c
    );
  }
  @future(callout=true)
  private static void continueRules() {
    AIExecutionContext c = context('multi');
    AINodeResult r = next(c);
    Datetime started = System.now();
    Assert.isTrue(AIToolLoop.more(c, r, started, false));
    Assert.isFalse(AIToolLoop.more(c, r, started, true), 'Model is next.');
    r = next(c);
    Assert.areEqual('Tools', c.conversation.phase);
    Assert.isTrue(AIToolLoop.more(c, r, started, true), 'Reads can continue.');
    next(c);
    r = next(c);
    Assert.areEqual('Model', c.conversation.phase);
    Assert.isFalse(AIToolLoop.more(c, r, started, true));
    Assert.isFalse(AIToolLoop.more(c, r, started.addMinutes(-1), false));
    r.delayMinutes = 1;
    Assert.isFalse(AIToolLoop.more(c, r, started, false));
  }
  @IsTest
  static void revoked() {
    Test.startTest();
    AIExecutionContext c = context('one');
    expectPause(c);
    expectPause(c);
    update new AI_Agent__c(Id = c.claim.Agent__c, Tool_Configuration__c = null);
    Integer before = Limits.getCallouts();
    Assert.areEqual('TOOL_AUTH_CHANGED', next(c).metadata.get('errorCode'));
    Assert.areEqual(before, Limits.getCallouts());
    Test.stopTest();
  }
  @IsTest
  static void projectLaunchGuidance() {
    Id workflow = [SELECT Id FROM AI_Workflow__c LIMIT 1].Id;
    Assert.areEqual(
      true,
      AIRequirementController.preview(workflow).get('requiresProject')
    );
    AI_Requirement__c draft = new AI_Requirement__c(
      Name = 'Review',
      Description__c = 'Read repository',
      Workflow__c = workflow
    );
    insert draft;
    AI_Project__c offline = new AI_Project__c(Name = 'Offline');
    insert offline;
    for (
      String message : new List<String>{
        'Select an AI Project',
        'Test Connection'
      }
    ) {
      String rev = (String) AIRequirementController.detail(draft.Id)
        .get('revision');
      try {
        AIRequirementController.launch(draft.Id, rev, null);
        Assert.fail();
      } catch (AuraHandledException e) {
        Assert.isTrue(e.getMessage().contains(message), e.getMessage());
      }
      Assert.isTrue(AIRequirementController.history(draft.Id).isEmpty());
      draft.Project__c = offline.Id;
      update draft;
    }
  }
  @IsTest
  static void multiple() {
    Test.startTest();
    AIExecutionContext c = context('multi');
    expectPause(c);
    expectPause(c);
    expectPause(c);
    Assert.areEqual(1, c.conversation.cursor);
    c.conversation = (AIToolLoop.State) JSON.deserialize(
      JSON.serialize(c.conversation),
      AIToolLoop.State.class
    );
    expectPause(c);
    AINodeResult last = next(c);
    Assert.areEqual(
      'See README.md',
      last.output.text,
      last.error ?? 'expected output'
    );
    Assert.areEqual(120, c.totalTokens);
    Assert.isFalse(c.conversation.trace().contains('sample text'));
    Assert.isTrue(c.conversation.trace().contains('README.md'));
    Test.stopTest();
  }
  @IsTest
  static void pinnedAcrossAgents() {
    Test.startTest();
    AIExecutionContext c = context('final');
    expectPause(c);
    Datetime initialized = c.repository.initializedAt;
    Assert.isNotNull(initialized);
    Assert.areEqual('e'.repeat(40), c.repository.instructionBlobSha);
    Assert.areEqual('Completed', next(c).status);
    c.conversation = null;
    c.currentNode = 'architect';
    c.claim.Agent__c = c.agents.get('solution_architect').Id;
    Test.setMock(HttpCalloutMock.class, new Mock('advanced'));
    Integer before = Limits.getCallouts();
    expectPause(c);
    Assert.areEqual(before + 1, Limits.getCallouts());
    Assert.areEqual(SHA, c.conversation.commitSha);
    Assert.areEqual(initialized, c.repository.initializedAt);
    Assert.areEqual('e'.repeat(40), c.conversation.instructionBlobSha);
    Test.stopTest();
  }
  @IsTest
  static void newRunBaseline() {
    AIExecutionContext old = context('final');
    AI_Requirement__c q = new AI_Requirement__c(
      Name = 'New run',
      Description__c = 'Read files',
      Project__c = old.repository.projectId,
      Workflow__c = [SELECT Id FROM AI_Workflow__c LIMIT 1]
      .Id
    );
    insert q;
    Id fresh = AIRunService.initialize(q.Id);
    AIWorkflowDispatcher.start(fresh);
    AIWorkflowDispatcher.claim(fresh, fresh);
    execute(step(fresh));
    AIWorkflowDispatcher.claim(fresh, fresh);
    Test.startTest();
    AIRunService.active = old;
    Test.setMock(HttpCalloutMock.class, new Mock('final'));
    expectPause(old);
    AIExecutionContext newer = AIExecutionContext.load(
      AIRunService.state(fresh)
    );
    newer.claim = step(fresh);
    AIRunService.active = newer;
    Test.setMock(HttpCalloutMock.class, new Mock('advanced'));
    expectPause(newer);
    Assert.areEqual(SHA, old.repository.commitSha);
    Assert.areEqual('d'.repeat(40), newer.repository.commitSha);
    Test.stopTest();
  }
  @IsTest
  static void activitySafety() {
    Assert.areEqual('OrderService', AIContextTrace.searchTerm('OrderService'));
    Assert.areEqual('[redacted]', AIContextTrace.searchTerm('clientSecret'));
    Assert.areEqual(
      '[redacted]',
      AIContextTrace.searchTerm('Authorization: Bearer example')
    );
    AIToolLoop.State s = new AIToolLoop.State();
    AIToolTypes.Result denied = new AIToolTypes.Result()
      .fail('SENSITIVE_FILE', 'private diagnostic');
    AIContextTrace.record(s, 'id', 'read_file', '.env', denied, false, null);
    String first = s.trace();
    AIContextTrace.record(s, 'id', 'read_file', '.env', denied, false, null);
    Assert.areEqual(first, s.trace());
    Assert.isFalse(
      first.contains('.env') || first.contains('private diagnostic')
    );
    Assert.areEqual('SENSITIVE_FILE', s.activity.get('id').status);
    Assert.isNull(s.activity.get('id').blobSha);
    denied.truncated = true;
    AIContextTrace.record(
      s,
      'search',
      'search_code',
      'src',
      denied,
      false,
      null
    );
    Assert.isTrue(s.activity.get('search').truncated);
    Assert.areEqual('[redacted]', s.activity.get('search').query);
    s.events.add('x'.repeat(33000));
    Assert.isTrue(
      s.trace().length() <= 32768 && s.trace().contains('"limited":true')
    );
  }
  @IsTest
  static void checkpoint() {
    Test.startTest();
    AIExecutionContext c = context('final');
    execute(c.claim);
    AIExecutionContext restored = AIExecutionContext.load(
      AIRunService.state(c.runId)
    );
    Assert.areEqual(SHA, restored.repository.commitSha);
    Map<String, Object> baseline = (Map<String, Object>) AIRunMonitoringService.detail(
        c.runId,
        true
      )
      .get('baseline');
    Assert.areEqual(SHA, baseline.get('commitSha'));
    Assert.areEqual('org/demo', baseline.get('repository'));
    Assert.areEqual('SUCCESS', baseline.get('instructionStatus'));
    Assert.areEqual('Model', restored.conversation.phase);
    execute(c.claim);
    Assert.areEqual(2, Limits.getCallouts());
    Assert.isNotNull(
      AIRunMonitoringService.inspect(c.runId, c.claim.Id).get('toolTrace')
    );
    finish(c.runId);
    Test.stopTest();
    Assert.areEqual(
      'architect',
      AIRunService.state(c.runId).Current_Node_Key__c
    );
    Assert.areEqual(60, AIRunService.state(c.runId).Total_Tokens__c);
  }
  @future(callout=true)
  private static void finish(Id run) {
    AIWorkflowDispatcher.simulate = true;
    Test.setMock(HttpCalloutMock.class, new Mock('final'));
    execute(step(run));
  }
  @IsTest
  static void repeats() {
    Test.startTest();
    AIExecutionContext c = context('repeat');
    expectPause(c);
    expectPause(c);
    expectPause(c);
    expectPause(c);
    Integer before = Limits.getCallouts();
    expectPause(c);
    Assert.areEqual(before, Limits.getCallouts());
    Assert.areEqual(1, c.conversation.avoidedReads);
    LLMRequest.ToolOutput cached = c.conversation.history[1].results[0];
    Assert.areEqual('call_2_0', cached.callId);
    Assert.areEqual('call_1_0', cached.sourceCallId);
    Assert.isTrue(c.conversation.activity.get('call_2_0').cached);
    Assert.areEqual(
      'f'.repeat(40),
      c.conversation.activity.get('call_2_0').blobSha
    );
    Assert.isFalse(cached.output.contains('sample text'));
    expectPause(c);
    // The first repeats only remind the model. The fourth one stops the run.
    c.conversation.repeats = 2;
    expectPause(c);
    LLMRequest.ToolOutput reminder = c.conversation.history[2].results[0];
    Assert.isTrue(reminder.output.contains('You already have this result'));
    Assert.areEqual(before + 1, Limits.getCallouts(), 'GitHub was not asked');
    expectPause(c);
    Assert.areEqual('REPEATED_TOOL_CALL', next(c).metadata.get('errorCode'));
    Test.stopTest();
  }
  // One case per test, because each round is a transaction of its own in use.
  private static void refused(String mode, String code) {
    Test.startTest();
    AIExecutionContext c = context(mode);
    expectPause(c);
    expectPause(c);
    expectPause(c);
    String output = c.conversation.history[0].results[0].output;
    Assert.isTrue(output.contains(code), output);
    AINodeResult r = next(c);
    Assert.areEqual('See README.md', r.output.text, r.metadata.toString());
    Test.stopTest();
  }
  @IsTest
  static void deniedTool() {
    refused('denied', 'NOT_AUTHORIZED');
  }
  @IsTest
  static void invalidArguments() {
    refused('invalid', 'INVALID_ARGUMENTS');
  }
  @IsTest
  static void sensitiveFile() {
    refused('secret', 'SENSITIVE_FILE');
  }
  @IsTest
  static void sixReadsAfterFourCalls() {
    Test.startTest();
    AIExecutionContext c = context('six');
    expectPause(c);
    c.conversation.calls = 4;
    c.conversation.rounds = 3;
    expectPause(c);
    Assert.areEqual(6, c.conversation.pending.size());
    for (Integer i = 0; i < 6; i++)
      expectPause(c);
    Assert.areEqual(10, c.conversation.calls);
    Assert.areEqual('See README.md', next(c).output.text);
    Assert.areEqual(10, Limits.getCallouts());
    Test.stopTest();
  }
  private static AIToolTypes.Result fileOf(Integer size) {
    AIGitHubService.FileContent file = new AIGitHubService.FileContent();
    file.content = 'x'.repeat(size);
    AIToolTypes.Result r = new AIToolTypes.Result();
    r.success = true;
    r.truncated = false;
    r.output = new Map<String, Object>{ 'commitSha' => SHA, 'file' => file };
    return r;
  }
  @IsTest
  static void longFilesShareOneBatch() {
    AIToolLoop.State s = new AIToolLoop.State();
    s.cursor = 0;
    s.history = new List<LLMRequest.Turn>{ new LLMRequest.Turn() };
    s.pending = new List<LLMResponse.ToolCall>{ new LLMResponse.ToolCall() };
    AIToolTypes.Result r = fileOf(20000);
    Assert.isFalse(AIToolLoop.shorten(s, r));
    Assert.isFalse(r.truncated);

    // Ten long reads keep the earlier 8,000-character previews.
    for (Integer i = 0; i < 9; i++)
      s.pending.add(new LLMResponse.ToolCall());
    Integer total = 0;
    for (s.cursor = 0; s.cursor < 10; s.cursor++) {
      r = fileOf(20000);
      AIToolLoop.shorten(s, r);
      LLMRequest.ToolOutput item = new LLMRequest.ToolOutput();
      item.output = JSON.serialize(r);
      total += item.output.length();
      s.history[0].results.add(item);
    }
    Assert.isTrue(total < 100000, 'Total ' + total);
    Assert.isTrue(r.truncated);
    Assert.isTrue(r.message.contains('again'));
    Assert.isFalse(AIToolLoop.shorten(s, fileOf(8000)));
  }
  @IsTest
  static void rereadsAShortenedFile() {
    Test.startTest();
    AIExecutionContext c = context('long');
    expectPause(c);
    expectPause(c);
    // Another result already fills this batch.
    LLMRequest.ToolOutput item = new LLMRequest.ToolOutput();
    item.callId = 'other';
    item.output = 'x'.repeat(50000);
    c.conversation.history[0].results.add(item);
    c.conversation.chars += 50000;
    Integer seen = c.conversation.seen.size();
    expectPause(c);
    List<LLMRequest.ToolOutput> results = c.conversation.history[0].results;
    Assert.isTrue(results[1].output.contains('Shortened to fit'));
    Assert.isNull(results[1].fileKey);
    Assert.areEqual(seen, c.conversation.seen.size());
    Test.stopTest();
  }
  @IsTest
  static void overflowIsCorrelated() {
    Test.startTest();
    AIExecutionContext c = context('overflow');
    expectPause(c);
    c.conversation.calls = 14;
    expectPause(c);
    Assert.areEqual(1, c.conversation.pending.size());
    expectPause(c);
    Assert.areEqual(15, c.conversation.calls);
    Assert.areEqual('See README.md', next(c).output.text);
    Assert.areEqual(5, Limits.getCallouts());
    Test.stopTest();
  }
  @IsTest
  static void batchBound() {
    Test.startTest();
    AIExecutionContext c = context('eleven');
    expectPause(c);
    expectPause(c);
    Assert.areEqual(10, c.conversation.pending.size());
    Assert.areEqual('file_10', c.conversation.history[0].results[0].callId);
    Assert.areEqual(0, c.conversation.calls);
    Test.stopTest();
  }
  @IsTest
  static void limits() {
    Test.startTest();
    AIExecutionContext c = context('many');
    expectPause(c);
    Assert.areEqual('TOOL_CALL_LIMIT', next(c).metadata.get('errorCode'));
    c = context('one');
    expectPause(c);
    c.conversation.rounds = 8;
    Assert.areEqual('MODEL_ROUND_LIMIT', next(c).metadata.get('errorCode'));
    c = context('one');
    expectPause(c);
    c.conversation.calls = 15;
    Assert.areEqual('TOOL_CALL_LIMIT', next(c).metadata.get('errorCode'));
    c = context('one');
    expectPause(c);
    expectPause(c);
    c.conversation.chars = 100000;
    Assert.areEqual('TOOL_OUTPUT_LIMIT', next(c).metadata.get('errorCode'));
    Test.stopTest();
  }
  @IsTest
  static void transientRead() {
    Test.startTest();
    AIExecutionContext c = context('retry');
    expectPause(c);
    expectPause(c);
    Assert.areEqual(1, next(c).delayMinutes);
    Assert.areEqual(2, next(c).delayMinutes);
    expectPause(c);
    Assert.areEqual(2, c.conversation.retries);
    Assert.isTrue(
      c.conversation.history[0].results[0].output.contains('SERVER_ERROR')
    );
    Test.stopTest();
  }
  @IsTest
  static void explorationRounds() {
    Test.startTest();
    AIExecutionContext c = context('explore');
    expectPause(c);
    for (Integer i = 1; i <= 3; i++) {
      expectPause(c);
      expectPause(c);
      LLMRequest.ToolOutput reply = c.conversation.history[i - 1].results[0];
      Assert.areEqual('call_' + i + '_0', reply.callId);
      Assert.isTrue(reply.output.contains(SHA), reply.output);
    }
    AINodeResult result = next(c);
    Assert.areEqual('See README.md', result.output.text);
    Assert.isFalse(result.input.contains('Project convention'));
    Assert.isTrue(c.conversation.trace().contains('query=[redacted]'));
    Assert.isFalse(c.conversation.trace().contains('sample'));
    Assert.areEqual(10, Limits.getCallouts());
    Test.stopTest();
  }
  @IsTest
  static void instructionPolicy() {
    Test.startTest();
    AIExecutionContext c = context('missing');
    expectPause(c);
    Assert.areEqual('MISSING_INSTRUCTIONS', c.conversation.instructionStatus);
    Assert.areEqual('See README.md', next(c).output.text);
    c = context('unsafe');
    Assert.areEqual(
      'SENSITIVE_INSTRUCTIONS',
      next(c).metadata.get('errorCode')
    );
    Assert.isNull(c.conversation.projectNotes);
    c = context('final');
    c.agents.get(c.workflow.getNode(c.currentNode).agentKey)
      .Tool_Configuration__c = '["list_files"]';
    expectPause(c);
    Assert.areEqual('NO_FILE_GRANT', c.conversation.instructionStatus);
    Test.stopTest();
  }
  @IsTest
  static void instructionReuseAndUsage() {
    Test.startTest();
    AIExecutionContext c = context('notes');
    expectPause(c);
    expectPause(c);
    Integer first = c.conversation.lastEstimate;
    expectPause(c);
    Assert.areEqual(1, c.conversation.avoidedReads);
    Assert.isFalse(c.conversation.inspected);
    Assert.areEqual('See README.md', next(c).output.text);
    Assert.areEqual(4, Limits.getCallouts());
    Assert.areEqual(
      first + c.conversation.lastEstimate,
      c.conversation.estimatedInput
    );
    Assert.areEqual(100, c.conversation.input);
    Assert.areEqual(20, c.conversation.output);
    Assert.areEqual(120, c.totalTokens);
    Assert.isTrue(c.conversation.estimatedInput > c.conversation.input);
    Integer events = c.conversation.events.size();
    Assert.isTrue(c.conversation.trace().contains('Avoided reads 1'));
    Assert.isTrue(c.conversation.trace().contains('40 reused input'));
    Assert.areEqual(events, c.conversation.events.size());
    Test.stopTest();
  }
  @IsTest
  static void monthlyBudget() {
    update as system new AI_Project__c(
      Id = [SELECT Id FROM AI_Project__c LIMIT 1]
      .Id,
      Monthly_Token_Budget__c = 1
    );
    Test.startTest();
    AIExecutionContext c = context('one');
    AINodeResult r = next(c);
    for (Integer i = 0; i < 3 && r.checkpoint; i++)
      r = next(c);
    Test.stopTest();
    Assert.areEqual(AIUsageBudget.CODE, r.metadata.get('errorCode'));
    Assert.areEqual(0, c.conversation.total, 'No model request was sent.');
  }
  @IsTest
  static void requiredContext() {
    Test.startTest();
    AIExecutionContext c = context('final');
    expectPause(c);
    c.maxTokens = 4000;
    c.conversation.projectNotes = 'mandatory'.repeat(1000);
    Integer before = Limits.getCallouts();
    AINodeResult result = next(c);
    Assert.areEqual('CONTEXT_BUDGET', result.metadata.get('errorCode'));
    Assert.areEqual(before, Limits.getCallouts());
    Assert.areEqual(9000, c.conversation.projectNotes.length());
    Assert.areEqual(0, c.totalTokens);
    Test.stopTest();
  }
  @IsTest
  static void compactReplay() {
    Test.startTest();
    AIExecutionContext c = context('multi');
    expectPause(c);
    expectPause(c);
    expectPause(c);
    AIToolLoop.State s = c.conversation;
    LLMRequest.Turn turn = s.history[0];
    String providerItems = turn.continuation;
    LLMRequest.ToolOutput file = turn.results[0];
    String key = file.fileKey;
    Assert.areEqual('call_1_0', AIContextBudget.retained(s, key));
    Assert.areNotEqual(
      key,
      AIContextBudget.identity(c.repository, 'readme.md')
    );
    AIToolLoop.Snapshot changed = c.repository.clone();
    changed.commitSha = 'c'.repeat(40);
    Assert.areNotEqual(key, AIContextBudget.identity(changed, 'README.md'));
    Assert.areEqual(0, AIContextBudget.compact(s, 1000));
    expectPause(c);
    LLMRequest.ToolOutput listing = turn.results[1];
    String body = JSON.serialize(
      new Map<String, Object>{
        'output' => new List<String>{
          'src',
          'docs',
          'classes',
          'x'.repeat(12000)
        }
      }
    );
    s.chars += body.length() - listing.output.length();
    listing.output = body;
    c.maxTokens = 7000;
    AINodeResult result = next(c);
    Assert.areEqual(
      'See README.md',
      result.output.text,
      result.error ?? 'final'
    );
    Assert.areEqual(1, s.compactions);
    Assert.isTrue(s.activity.get('call_1_1').compacted);
    Assert.areEqual('f'.repeat(40), s.activity.get('call_1_0').blobSha);
    Assert.isTrue(
      listing.output.contains('compacted') && listing.output.contains('docs')
    );
    Assert.areEqual('call_1_1', listing.callId);
    Assert.areEqual(providerItems, turn.continuation);
    Assert.isTrue(file.output.contains('sample text'));
    Assert.areEqual(2000, s.reservedOutput);
    Assert.isTrue(s.lastEstimate + s.reservedOutput <= 7000);
    Test.stopTest();
  }
  @IsTest
  static void protectMandatoryAndRecent() {
    AIToolLoop.State s = new AIToolLoop.State();
    s.commitSha = SHA;
    LLMRequest req = new LLMRequest();
    req.instructions = 'Security and role';
    req.prompt = 'business acceptance and approved design';
    req.responseFormat = AIChangeSet.responseFormat();
    req.maxOutputTokens = 4000;
    req.history = s.history;
    String mandatory = JSON.serialize(req);
    for (Integer i = 0; i < 2; i++) {
      LLMRequest.Turn turn = new LLMRequest.Turn();
      turn.continuation = 'opaque' + i;
      LLMRequest.ToolOutput item = new LLMRequest.ToolOutput();
      item.category = 'file';
      item.signature = 'sig' + i;
      item.path = 'src/file' + i;
      item.fileKey = 'key' + i;
      item.callId = 'call' + i;
      item.output = 'sample'.repeat(1000);
      s.chars += item.output.length();
      s.seen.add(item.signature);
      turn.results.add(item);
      s.history.add(turn);
    }
    Integer cost = AIContextBudget.estimate(req);
    Assert.isTrue(AIContextBudget.fit(req, s, cost + 3999));
    Assert.areEqual(4000, req.maxOutputTokens);
    Assert.isFalse(s.seen.contains('sig0'));
    Assert.isNull(AIContextBudget.retained(s, 'key0'));
    Assert.isTrue(s.history[0].results[0].output.contains('src/file0'));
    Assert.areEqual(6000, s.history[1].results[0].output.length());
    Assert.isFalse(AIContextBudget.fit(req, s, 4000));
    req.history = new List<LLMRequest.Turn>();
    Assert.areEqual(mandatory, JSON.serialize(req));
  }
  @IsTest
  static void providerThrottle() {
    Test.startTest();
    AIExecutionContext c = context('throttle');
    expectPause(c);
    Assert.areEqual(2, next(c).delayMinutes);
    Assert.areEqual('See README.md', next(c).output.text);
    Assert.areEqual(4, Limits.getCallouts());
    Assert.areEqual(c.conversation.lastEstimate, c.conversation.estimatedInput);
    Assert.areEqual(60, c.conversation.total);
    Test.stopTest();
  }
  @IsTest
  static void providerFailures() {
    Test.startTest();
    AIExecutionContext c = context('incomplete');
    expectPause(c);
    Assert.areEqual('MODEL_INCOMPLETE', next(c).metadata.get('errorCode'));
    c = context('api');
    expectPause(c);
    Integer waited = 0;
    for (Integer i = 0; i < 5; i++) {
      AINodeResult r = next(c);
      Assert.isTrue(r.checkpoint && r.delayMinutes <= 10);
      waited += r.delayMinutes;
    }
    Assert.areEqual(28, waited);
    AINodeResult last = next(c);
    Assert.areEqual('HTTP_500', last.metadata.get('errorCode'));
    Assert.isFalse(c.conversation.trace().contains('private'));
    Test.stopTest();
  }
  @IsTest
  static void survivesAShortOutage() {
    Test.startTest();
    AIExecutionContext c = context('outage');
    expectPause(c);
    Assert.areEqual(1, next(c).delayMinutes);
    Assert.areEqual(2, next(c).delayMinutes);
    Assert.areEqual(0, c.conversation.rounds, 'No answer was used up.');
    Assert.isTrue(c.conversation.trace().contains('Round 1 HTTP_503 retry 1'));
    Assert.areEqual('See README.md', next(c).output.text);
    Assert.areEqual(60, c.conversation.total);
    Test.stopTest();
  }
  private static LLMRequest.ToolOutput sharedOutput(
    String category,
    String path,
    Map<String, Object> output
  ) {
    LLMRequest.ToolOutput item = new LLMRequest.ToolOutput();
    item.category = category;
    item.path = path;
    item.fileKey = category == 'file' ? 'key ' + path : null;
    item.output = JSON.serialize(
      new Map<String, Object>{
        'success' => true,
        'truncated' => false,
        'output' => output
      }
    );
    return item;
  }
  private static LLMRequest.ToolOutput sharedFile(String path, String text) {
    return sharedOutput(
      'file',
      path,
      new Map<String, Object>{
        'commitSha' => SHA,
        'file' => new Map<String, Object>{
          'path' => path,
          'sha' => 'f'.repeat(40),
          'content' => text
        }
      }
    );
  }
  private static AIToolLoop.State reading(List<LLMRequest.ToolOutput> results) {
    AIToolLoop.State s = new AIToolLoop.State();
    s.commitSha = SHA;
    LLMRequest.Turn turn = new LLMRequest.Turn();
    turn.results = results;
    s.history.add(turn);
    return s;
  }
  @IsTest
  static void nextAgentGetsTheSameFiles() {
    AIExecutionContext c = context('shared');
    c.conversation = reading(
      new List<LLMRequest.ToolOutput>{
        sharedFile('README.md', 'sample text'),
        sharedOutput(
          'listing',
          null,
          new Map<String, Object>{
            'complete' => true,
            'entries' => new List<Object>{
              new Map<String, String>{ 'path' => 'README.md' },
              new Map<String, String>{ 'path' => 'docs/a.md' }
            }
          }
        )
      }
    );
    AISharedFiles.collect(c);
    Assert.isNull(AISharedFiles.load(c.sharedFiles, 'c'.repeat(40)));
    c.conversation = null;
    Test.startTest();
    expectPause(c);
    Assert.isTrue(
      c.conversation.trace().contains('Shared files 1 · README.md')
    );
    Assert.isTrue(c.conversation.inspected);
    expectPause(c);
    Integer before = Limits.getCallouts();
    expectPause(c);
    expectPause(c);
    Assert.areEqual(before, Limits.getCallouts(), 'GitHub was not asked.');
    Assert.areEqual(2, c.conversation.avoidedReads);
    Assert.areEqual(
      'f'.repeat(40),
      c.conversation.activity.get('call_1_0').blobSha
    );
    Assert.areEqual('See README.md', next(c).output.text);
    Test.stopTest();
  }
  @IsTest
  static void sharedFilesKeepTheNewestAndStaySmall() {
    AIExecutionContext c = context('final');
    c.conversation = reading(
      new List<LLMRequest.ToolOutput>{
        sharedFile('a.js', 'a'.repeat(60)),
        sharedFile('b.js', 'b'.repeat(30))
      }
    );
    AISharedFiles.maxChars = 100;
    AISharedFiles.collect(c);
    Id first = c.sharedFiles;
    Assert.areEqual(2, AISharedFiles.load(first, SHA).files.size());
    // Nothing new was read, so nothing is saved again.
    c.conversation = reading(new List<LLMRequest.ToolOutput>());
    AISharedFiles.collect(c);
    Assert.areEqual(first, c.sharedFiles);
    c.conversation = reading(
      new List<LLMRequest.ToolOutput>{ sharedFile('c.js', 'c'.repeat(50)) }
    );
    AISharedFiles.collect(c);
    AISharedFiles.Library shared = AISharedFiles.load(c.sharedFiles, SHA);
    Assert.areEqual('c.js', shared.files[0].path);
    Assert.areEqual('b.js', shared.files[1].path);
    Assert.areEqual(2, shared.files.size(), 'a.js had no room.');
  }
  @IsTest
  static void continuesAfterAFailedStep() {
    Id run = [SELECT Id FROM AI_Run__c LIMIT 1].Id;
    Test.startTest();
    fail(run);
    Test.stopTest();
    AIWorkflowDispatcher.simulate = true;
    AI_Run__c stopped = AIRunService.state(run);
    Assert.areEqual('Failed', stopped.Status__c);
    Assert.areEqual(2, stopped.Completed_Steps__c);
    Map<String, Object> build = AIBuildController.progress(run);
    Assert.areEqual(true, build.get('canContinue'));
    Assert.isTrue(((String) build.get('advice')).contains('Continue'));

    AIBuildController.resume(run);
    AI_Run__c row = AIRunService.state(run);
    Assert.areEqual('In Progress', row.Status__c);
    Assert.areEqual('ba', row.Current_Node_Key__c);
    Assert.areEqual(1, row.Completed_Steps__c);
    Assert.isTrue(row.Execution_Deadline__c > System.now().addMinutes(110));
    AIWorkflowDispatcher.claim(run, run);
    Assert.areEqual('ba', step(run).Node_Key__c);
    Assert.areEqual(2, step(run).Attempt_Number__c);
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM AI_Step_Run__c
        WHERE Run__c = :run AND Node_Key__c = 'start'
      ],
      'Finished steps are not repeated.'
    );
    refuseToContinue(run);
  }
  private static void refuseToContinue(Id run) {
    try {
      AIBuildController.resume(run);
      Assert.fail('Expected a refusal');
    } catch (AuraHandledException e) {
      Assert.isTrue(String.isNotBlank(e.getMessage()));
    }
  }
  @future(callout=true)
  private static void fail(Id run) {
    AIWorkflowDispatcher.simulate = true;
    Test.setMock(HttpCalloutMock.class, new Mock('incomplete'));
    execute(step(run));
  }
  // Builds end in a background job, where a trigger has fewer rights.
  private class Ending implements Queueable {
    public void execute(QueueableContext context) {
      AIWorkflowDispatcher.simulate = true;
      Id run = [SELECT Id FROM AI_Run__c LIMIT 1].Id;
      AI_Step_Run__c lost = step(run);
      AIWorkflowDispatcher.reconcile(
        run,
        lost.Execution_Key__c,
        lost.Execution_Token__c,
        (Id) lost.Async_Job_Id__c,
        false
      );
      Assert.areEqual('Failed', AIRunService.state(run).Status__c);
      Assert.areEqual(new List<Id>{ run }, AIRunNotification.scheduled);
    }
  }
  @IsTest
  static void notifiesFromABackgroundJob() {
    Test.startTest();
    System.enqueueJob(new Ending());
    Test.stopTest();
    Assert.areEqual(
      'Failed',
      [SELECT Status__c FROM AI_Run__c LIMIT 1].Status__c
    );
  }
  @IsTest
  static void continuesAfterALostRequest() {
    AIWorkflowDispatcher.simulate = true;
    Id run = [SELECT Id FROM AI_Run__c LIMIT 1].Id;
    AI_Step_Run__c lost = step(run);
    AIWorkflowDispatcher.reconcile(
      run,
      lost.Execution_Key__c,
      lost.Execution_Token__c,
      (Id) lost.Async_Job_Id__c,
      false
    );
    Assert.areEqual(
      'EXTERNAL_OUTCOME_UNKNOWN',
      AIRunService.state(run).Error_Details__c
    );
    Assert.areEqual(new List<Id>{ run }, AIRunNotification.scheduled);
    new AIRunNotification(run).execute(null);
    Assert.areEqual('Your build stopped', AIRunNotification.title);
    Assert.isTrue(AIRunNotification.target.contains('Run_Monitoring'));
    update as system new AI_Project__c(
      Id = [SELECT Id FROM AI_Project__c LIMIT 1]
      .Id,
      Build_Workflow_Key__c = [
        SELECT Workflow_Key__c
        FROM AI_Workflow__c
        LIMIT 1
      ]
      .Workflow_Key__c
    );
    new AIRunNotification(run).execute(null);
    Assert.isTrue(AIRunNotification.target.contains('AgentOps_Build'));
    Assert.isTrue(AIRunNotification.target.contains(String.valueOf(run)));

    AIRunService.resume(run);
    AIWorkflowDispatcher.claim(run, run);
    Assert.areEqual(2, step(run).Attempt_Number__c);
    // A continued run sends nothing until it ends again.
    AIRunNotification.title = null;
    new AIRunNotification(run).execute(null);
    Assert.isNull(AIRunNotification.title);
  }
  @IsTest
  static void continuesOnlyWhatCanSucceed() {
    Assert.isTrue(AIRunContinuation.allows('agent', 'HTTP_503'));
    Assert.isTrue(AIRunContinuation.allows('agent', 'PROPOSAL_UNAVAILABLE'));
    Assert.isFalse(AIRunContinuation.allows('agent', 'HUMAN_REQUIRED'));
    Assert.isFalse(AIRunContinuation.allows('agent', 'PROJECT_CHANGED'));
    Assert.isTrue(AIRunContinuation.allows('publishChanges', 'SERVER_ERROR'));
    Assert.isFalse(
      AIRunContinuation.allows(
        'publishChanges',
        'BASE_ADVANCED_REFRESH_PROPOSAL'
      )
    );
    Assert.isFalse(
      AIRunContinuation.allows('runAutomatedTests', 'CI_GATE_FAILED')
    );
    Assert.isFalse(AIRunContinuation.allows('end', 'HTTP_503'));
  }
  @IsTest
  static void configuration() {
    try {
      AIToolLoop.bind(null);
      Assert.fail();
    } catch (AIExecutionContext.ExecutionException e) {
      Assert.isNotNull(e.getMessage());
    }
    Test.startTest();
    AIExecutionContext c = context('one');
    expectPause(c);
    update new AI_Project__c(
      Id = c.repository.projectId,
      GitHub_Enabled__c = false
    );
    Assert.areEqual('PROJECT_CHANGED', next(c).metadata.get('errorCode'));
    try {
      AIToolLoop.bind(c.repository.projectId);
      Assert.fail();
    } catch (AIExecutionContext.ExecutionException e) {
      Assert.isNotNull(e.getMessage());
    }
    Assert.isTrue(AIRepositoryPolicy.blocked('src/.ssh/id_rsa'));
    Assert.isTrue(
      AIRepositoryPolicy.sensitive('-----BEGIN RSA PRIVATE KEY-----')
    );
    Test.stopTest();
  }
}
