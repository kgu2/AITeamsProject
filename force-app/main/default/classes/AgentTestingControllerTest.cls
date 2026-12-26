@IsTest
private class AgentTestingControllerTest {
  private static AI_Agent__c saved(String template) {
    AI_Agent__c a = new AI_Agent__c(
      Name = 'Test',
      Agent_Key__c = 'tester',
      System_Prompt__c = 'Saved instructions',
      User_Prompt_Template__c = template,
      Provider__c = 'OpenAI',
      Model__c = 'gpt-4.1-mini',
      Max_Output_Tokens__c = 512,
      Is_Active__c = true
    );
    insert a;
    return a;
  }

  private class Mock implements HttpCalloutMock {
    String expected;
    String scenario;
    Mock(String expected, String scenario) {
      this.expected = expected;
      this.scenario = scenario;
    }
    public HttpResponse respond(HttpRequest req) {
      Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(
        req.getBody()
      );
      Assert.areEqual(expected, body.get('input'));
      Assert.areEqual('Saved instructions', body.get('instructions'));
      Assert.areEqual('gpt-4.1-mini', body.get('model'));
      Assert.areEqual(512, body.get('max_output_tokens'));
      HttpResponse r = new HttpResponse();
      r.setStatusCode(scenario == 'failure' ? 429 : 200);
      if (scenario == 'failure')
        r.setBody('sensitive payload');
      else if (scenario == 'incomplete')
        r.setBody(
          '{"status":"incomplete","incomplete_details":{"reason":"max_output_tokens"}}'
        );
      else
        r.setBody(
          '{"status":"completed","id":"resp","model":"actual","output":[{"type":"message","content":[{"type":"output_text","text":"OK"}]}]}'
        );
      return r;
    }
  }

  @IsTest
  static void previewAndExecute() {
    AI_Agent__c a = saved('{{a}} / {{b}} / {{a}}');
    Map<String, String> vars = new Map<String, String>{
      'a' => '$1\n{{b}}',
      'b' => 'JSON'
    };
    Test.startTest();
    Map<String, String> preview = AgentTestingController.previewPrompt(
      a.Id,
      'ignored',
      vars
    );
    Assert.areEqual(0, Limits.getCallouts());
    Assert.areEqual('Saved instructions', preview.get('systemPrompt'));
    Assert.areEqual('$1\n{{b}} / JSON / $1\n{{b}}', preview.get('userPrompt'));
    Test.setMock(
      HttpCalloutMock.class,
      new Mock(preview.get('userPrompt'), 'success')
    );
    AIPlaygroundResponse result = AgentTestingController.executeAgent(
      a.Id,
      'ignored',
      vars
    );
    Test.stopTest();
    Assert.areEqual('OK', result.outputText);
    Assert.areEqual('actual', result.model);
    Assert.areEqual('completed', result.status);
    Assert.isNull(result.totalTokens);
    Assert.isNotNull(result.durationMs);
  }

  private static void rejected(Id agentId, String expected) {
    try {
      AgentTestingController.executeAgent(agentId, 'Direct', null);
      Assert.fail('Expected rejection');
    } catch (AuraHandledException ex) {
      Assert.isTrue(ex.getMessage().contains(expected), ex.getMessage());
      Assert.isFalse(ex.getMessage().contains('sensitive payload'));
    }
  }

  @IsTest
  static void revalidatesSavedConfiguration() {
    AI_Agent__c a = saved('Static');
    Assert.areEqual(
      'Static',
      AgentTestingController.previewPrompt(a.Id, 'ignored', null)
        .get('userPrompt')
    );
    a.Is_Active__c = false;
    update a;
    rejected(a.Id, 'inactive');
    a.Is_Active__c = true;
    a.Output_Format__c = 'JSON';
    update a;
    rejected(a.Id, 'Only text');
    a.Output_Format__c = 'Text';
    a.User_Prompt_Template__c = 'Required {{x}}';
    update a;
    rejected(a.Id, 'Missing template variable');
    try {
      AgentTestingController.previewPrompt(
        a.Id,
        null,
        new Map<String, String>{ 'x' => ' ' }
      );
      Assert.fail('Expected missing input');
    } catch (AuraHandledException ex) {
      Assert.isTrue(ex.getMessage().contains('variable: x'));
    }
    delete a;
    rejected(a.Id, 'not found');
    Assert.areEqual(0, Limits.getCallouts());
  }

  @IsTest
  static void directAndFailures() {
    AI_Agent__c a = saved(null);
    Assert.areEqual(
      'Direct',
      AgentTestingController.previewPrompt(a.Id, 'Direct', null)
        .get('userPrompt')
    );
    Test.startTest();
    Test.setMock(HttpCalloutMock.class, new Mock('Direct', 'failure'));
    rejected(a.Id, '429');
    Test.setMock(HttpCalloutMock.class, new Mock('Direct', 'incomplete'));
    rejected(a.Id, 'incomplete');
    Test.stopTest();
  }

  @IsTest
  static void respectsAccess() {
    AI_Agent__c a = saved('Static');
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
      rejected(a.Id, 'access denied');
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
      rejected(a.Id, 'not found');
      try {
        AgentTestingController.previewPrompt(a.Id, null, null);
        Assert.fail('Private agent');
      } catch (AuraHandledException ex) {
        Assert.isTrue(ex.getMessage().contains('not found'));
      }
    }
  }
}
