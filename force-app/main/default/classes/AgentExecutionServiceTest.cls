@IsTest
private class AgentExecutionServiceTest {
  private static AI_Agent__c agent() {
    return new AI_Agent__c(
      Name = 'Test',
      Agent_Key__c = 'test_agent',
      Is_Active__c = true,
      Provider__c = 'OpenAI',
      System_Prompt__c = 'Be precise.'
    );
  }

  private class ProviderMock implements HttpCalloutMock {
    private String scenario;
    public Integer calls = 0;
    ProviderMock(String scenario) {
      this.scenario = scenario;
    }
    public HttpResponse respond(HttpRequest req) {
      calls++;
      Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(
        req.getBody()
      );
      Boolean custom = scenario == 'custom';
      Assert.areEqual('Be precise.', body.get('instructions'));
      Assert.areEqual(custom ? 'Explain JSON' : 'Direct', body.get('input'));
      Assert.areEqual(
        custom ? 'gpt-4.1-mini' : 'gpt-6-luna',
        body.get('model')
      );
      Assert.areEqual(custom ? 512 : 2000, body.get('max_output_tokens'));
      Assert.isFalse(body.containsKey('temperature'));
      Assert.isFalse(body.containsKey('top_p'));
      HttpResponse response = new HttpResponse();
      response.setStatusCode(scenario == 'failure' ? 429 : 200);
      if (scenario == 'failure')
        response.setBody('private provider detail');
      else if (scenario == 'incomplete')
        response.setBody(
          '{"status":"incomplete","incomplete_details":{"reason":"max_output_tokens"}}'
        );
      else
        response.setBody(
          '{"id":"resp_test","model":"resolved","status":"completed",' +
            '"usage":{"input_tokens":5,"output_tokens":2,"total_tokens":7},' +
            '"output":[{"type":"message","content":[{"type":"output_text","text":"OK"}]}]}'
        );
      return response;
    }
  }

  @IsTest
  static void runsByIdWithDefaults() {
    AI_Agent__c a = agent();
    insert a;
    Test.setMock(HttpCalloutMock.class, new ProviderMock('default'));
    Test.startTest();
    LLMResponse result = AgentExecutionService.execute(a.Id, 'Direct', null);
    Test.stopTest();
    Assert.areEqual('completed', result.status);
    Assert.areEqual('OK', result.outputText);
    Assert.areEqual('resolved', result.model);
    Assert.areEqual('resp_test', result.responseId);
    Assert.areEqual(7, result.totalTokens);
    Assert.areEqual(5, result.inputTokens);
    Assert.areEqual(2, result.outputTokens);
    Assert.isNotNull(result.durationMs);
  }

  @IsTest
  static void runsByKeyWithOverrides() {
    AI_Agent__c a = agent();
    a.Model__c = 'gpt-4.1-mini';
    a.Max_Output_Tokens__c = 512;
    a.User_Prompt_Template__c = 'Explain {{topic}}';
    insert a;
    Test.setMock(HttpCalloutMock.class, new ProviderMock('custom'));
    Test.startTest();
    LLMResponse result = AgentExecutionService.executeByKey(
      a.Agent_Key__c,
      'Do not append',
      new Map<String, String>{ 'topic' => 'JSON' }
    );
    Test.stopTest();
    Assert.areEqual('OK', result.outputText);
  }

  private static void expectError(
    String key,
    Map<String, String> vars,
    String expected
  ) {
    try {
      AgentExecutionService.executeByKey(key, ' ', vars);
      Assert.fail('Expected rejection');
    } catch (LLMException ex) {
      Assert.isTrue(ex.getMessage().contains(expected), ex.getMessage());
    }
  }

  @IsTest
  static void rejectsInvalidInputsBeforeCallout() {
    AI_Agent__c a = agent();
    a.Is_Active__c = false;
    insert a;
    expectError('unknown', null, 'not found');
    expectError(null, null, 'agent key');
    expectError(a.Agent_Key__c, null, 'inactive');
    a.Is_Active__c = true;
    update a;
    expectError(a.Agent_Key__c, null, 'blank');
    a.User_Prompt_Template__c = '{{topic}}';
    update a;
    expectError(a.Agent_Key__c, null, 'Missing template variable: topic');
    expectError(
      a.Agent_Key__c,
      new Map<String, String>{ 'topic' => ' ' },
      'blank'
    );
    a.Output_Format__c = 'JSON';
    update a;
    expectError(a.Agent_Key__c, null, 'Only text');
    a.Output_Format__c = 'Text';
    a.Output_Schema__c = '{}';
    update a;
    expectError(a.Agent_Key__c, null, 'Only text');
    a.Output_Schema__c = null;
    a.Tool_Configuration__c = '[]';
    update a;
    expectError(a.Agent_Key__c, null, 'Missing template variable: topic');
    a.Tool_Configuration__c = '["github_get_repository"]';
    update a;
    Assert.areEqual(
      'example',
      AgentExecutionService.prepare(
          a.Id,
          null,
          new Map<String, String>{ 'topic' => 'example' }
        )
        .prompt
    );
    Assert.areEqual(0, Limits.getCallouts());
  }

  @IsTest
  static void guardsAgainstInvalidConfigurationEvenWithoutValidationRules() {
    for (String field : new List<String>{ 'System_Prompt__c', 'Provider__c' }) {
      AI_Agent__c a = agent();
      a.put(field, field == 'Provider__c' ? 'Unknown' : null);
      try {
        AgentExecutionService.buildRequest(a, 'Direct', null);
        Assert.fail('Expected invalid configuration');
      } catch (LLMException ex) {
        Assert.isTrue(
          ex.getMessage()
            .contains(field == 'Provider__c' ? 'provider' : 'system prompt')
        );
      }
    }
    try {
      AgentExecutionService.execute(null, 'Direct', null);
      Assert.fail('Missing ID');
    } catch (LLMException ex) {
      Assert.isTrue(ex.getMessage().contains('valid AI Agent ID'));
    }
  }

  @IsTest
  static void surfacesSafeFailuresWithoutRetry() {
    AI_Agent__c a = agent();
    insert a;
    Test.startTest();
    for (String scenario : new List<String>{ 'failure', 'incomplete' }) {
      ProviderMock mock = new ProviderMock(scenario);
      Test.setMock(HttpCalloutMock.class, mock);
      try {
        AgentExecutionService.execute(a.Id, 'Direct', null);
        Assert.fail('Expected provider failure');
      } catch (LLMException ex) {
        Assert.isTrue(
          ex.getMessage().contains(scenario == 'failure' ? '429' : 'incomplete')
        );
        Assert.isFalse(ex.getMessage().contains('private provider detail'));
      }
      Assert.areEqual(1, mock.calls);
    }
    Test.stopTest();
  }

  @IsTest
  static void enforcesReadAccessAndPrivateSharing() {
    AI_Agent__c a = agent();
    insert a;
    User reader = new User(
      Alias = 'agreader',
      LastName = 'Reader',
      Email = 'reader@example.invalid',
      Username = 'reader.' +
        UserInfo.getOrganizationId() +
        '.' +
        Datetime.now().getTime() +
        '@example.invalid',
      ProfileId = [
        SELECT Id
        FROM Profile
        WHERE Name = 'Minimum Access - Salesforce'
        LIMIT 1
      ]
      .Id,
      TimeZoneSidKey = 'America/New_York',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert reader;
    }
    System.runAs(reader) {
      expectError(a.Agent_Key__c, null, 'access denied');
    }
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert new PermissionSetAssignment(
        AssigneeId = reader.Id,
        PermissionSetId = [
          SELECT Id
          FROM PermissionSet
          WHERE Name = 'AgentOps_Access'
        ]
        .Id
      );
    }
    System.runAs(reader) {
      expectError(a.Agent_Key__c, null, 'not found');
    }
  }
}
