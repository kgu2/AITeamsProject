@IsTest
private class AIPlaygroundControllerTest {
  private static final String SUCCESS =
    '{"id":"resp_1","model":"snapshot","status":"completed",' +
    '"output":[{"type":"message","content":[{"type":"output_text","text":"Done"}]}]}';
  private static Map<String, Object> sent;

  private class Mock implements HttpCalloutMock {
    Integer code;
    String body;
    Mock(Integer code, String body) {
      this.code = code;
      this.body = body;
    }
    public HttpResponse respond(HttpRequest req) {
      sent = (Map<String, Object>) JSON.deserializeUntyped(req.getBody());
      if (code == 0)
        throw new IllegalArgumentException('private detail');
      HttpResponse res = new HttpResponse();
      res.setStatusCode(code);
      res.setBody(body);
      return res;
    }
  }

  private static AIPlaygroundResponse runDefault() {
    return AIPlaygroundController.executePrompt(
      'Test prompt',
      null,
      null,
      null,
      null,
      null
    );
  }

  @IsTest
  static void defaultsWithoutUsage() {
    Test.setMock(HttpCalloutMock.class, new Mock(200, SUCCESS));
    AIPlaygroundResponse result = runDefault();
    Assert.areEqual('gpt-6-luna', sent.get('model'));
    Assert.areEqual(2000, sent.get('max_output_tokens'));
    Assert.areEqual('Test prompt', sent.get('input'));
    Assert.areEqual(4, sent.size());
    Assert.areEqual('snapshot', result.model);
    Assert.areEqual('Done', result.outputText);
    Assert.areEqual('completed', result.status);
    Assert.isTrue(result.durationMs != null && result.durationMs >= 0);
    Assert.isNull(result.inputTokens);
    Assert.isNull(result.outputTokens);
    Assert.isNull(result.totalTokens);
  }

  @IsTest
  static void customSettingsAndUsage() {
    String body = SUCCESS.replace(
      '{"id"',
      '{"usage":{"input_tokens":7,"output_tokens":3,"total_tokens":10},"id"'
    );
    Test.setMock(HttpCalloutMock.class, new Mock(200, body));
    AIPlaygroundResponse result = AIPlaygroundController.executePrompt(
      'Test prompt',
      'Be brief',
      'gpt-4.1-mini',
      512,
      0.2,
      0.9
    );
    Assert.areEqual('Be brief', sent.get('instructions'));
    Assert.areEqual('gpt-4.1-mini', sent.get('model'));
    Assert.areEqual(512, sent.get('max_output_tokens'));
    Assert.areEqual(0.2, sent.get('temperature'));
    Assert.areEqual(0.9, sent.get('top_p'));
    Assert.areEqual(7, result.inputTokens);
    Assert.areEqual(3, result.outputTokens);
    Assert.areEqual(10, result.totalTokens);
  }

  private static void invalid(
    String prompt,
    String instructions,
    String model,
    Integer tokens,
    Decimal temperature,
    Decimal topP,
    String expected
  ) {
    try {
      AIPlaygroundController.executePrompt(
        prompt,
        instructions,
        model,
        tokens,
        temperature,
        topP
      );
      Assert.fail('Expected validation failure');
    } catch (AuraHandledException ex) {
      Assert.isTrue(ex.getMessage().contains(expected), expected);
    }
  }

  @IsTest
  static void invalidInputsNeverCallOut() {
    Test.setMock(HttpCalloutMock.class, new Mock(200, SUCCESS));
    invalid('  ', null, null, null, null, null, 'Enter');
    invalid('x'.repeat(32001), null, null, null, null, null, 'characters');
    invalid('x', 'x'.repeat(8001), null, null, null, null, 'characters');
    invalid('x', null, 'x'.repeat(65), null, null, null, 'supported');
    invalid('x', null, 'unknown', null, null, null, 'supported');
    invalid('x', null, null, 15, null, null, 'output limit');
    invalid('x', null, null, 8193, null, null, 'output limit');
    invalid('x', null, null, null, 0.5, null, 'Omit');
    invalid('x', null, 'gpt-4.1-mini', null, 3, null, 'Temperature');
    invalid('x', null, 'gpt-4.1-mini', null, null, -1, 'Top P');
    Assert.isNull(sent);
  }

  private static void failure(Integer code, String body, String expected) {
    Test.setMock(HttpCalloutMock.class, new Mock(code, body));
    try {
      runDefault();
      Assert.fail('Expected safe controller error');
    } catch (AuraHandledException ex) {
      Assert.isTrue(ex.getMessage().contains(expected), expected);
      Assert.isFalse(ex.getMessage().contains('private detail'));
      Assert.isFalse(ex.getMessage().contains('Test prompt'));
    }
  }

  @IsTest
  static void providerFailures() {
    failure(401, 'private detail', 'Authentication');
    failure(429, 'private detail', 'rate limits');
    failure(500, 'private detail', 'server error');
    failure(200, 'private detail', 'Malformed');
    failure(
      200,
      '{"status":"incomplete","incomplete_details":{"reason":"max_output_tokens"}}',
      'Increase maxOutputTokens'
    );
  }

  @IsTest
  static void unexpectedFailure() {
    failure(0, '', 'contact your administrator');
  }
}
