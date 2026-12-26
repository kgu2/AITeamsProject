@IsTest
private class LLMServiceTest {
  private static final String SUCCESS =
    '{"id":"resp_1","model":"snapshot","status":"completed",' +
    '"output":[{"type":"reasoning"},{"type":"message","status":"completed","content":[' +
    '{"type":"output_text","text":"Hello"},{"type":"output_text","text":" world"}]},' +
    '{"type":"message","status":"completed","content":[{"type":"output_text","text":"!"}]}],' +
    '"usage":{"input_tokens":8,"output_tokens":5,"total_tokens":13}}';

  private class Mock implements HttpCalloutMock {
    Integer code;
    String body;
    Mock(Integer code, String body) {
      this.code = code;
      this.body = body;
    }
    public HttpResponse respond(HttpRequest req) {
      Assert.areEqual('POST', req.getMethod());
      Assert.areEqual('callout:OpenAI/v1/responses', req.getEndpoint());
      Assert.areEqual('application/json', req.getHeader('Content-Type'));
      Map<String, Object> sent = (Map<String, Object>) JSON.deserializeUntyped(
        req.getBody()
      );
      Assert.areEqual('chosen', sent.get('model'));
      Assert.areEqual('Say "hello"', sent.get('input'));
      Assert.areEqual(false, sent.get('store'));
      if (sent.containsKey('instructions')) {
        Assert.areEqual('Be brief', sent.get('instructions'));
        Assert.areEqual(100, sent.get('max_output_tokens'));
        Assert.areEqual(0.3, sent.get('temperature'));
        Assert.areEqual(0.8, sent.get('top_p'));
      } else {
        Assert.areEqual(3, sent.size());
      }
      if (code == 0)
        throw new CalloutException('private detail');
      HttpResponse res = new HttpResponse();
      res.setStatusCode(code);
      res.setBody(body);
      return res;
    }
  }

  private static LLMRequest sample() {
    LLMRequest req = new LLMRequest();
    req.provider = 'openai';
    req.model = 'chosen';
    req.prompt = 'Say "hello"';
    return req;
  }

  @IsTest
  static void multipleItemsAndUsage() {
    Test.setMock(HttpCalloutMock.class, new Mock(200, SUCCESS));
    LLMRequest req = sample();
    req.instructions = 'Be brief';
    req.maxOutputTokens = 100;
    req.temperature = 0.3;
    req.topP = 0.8;
    Test.startTest();
    LLMResponse result = LLMService.execute(req);
    Test.stopTest();
    Assert.areEqual('Hello world!', result.outputText);
    Assert.areEqual('OpenAI', result.provider);
    Assert.areEqual('snapshot', result.model);
    Assert.areEqual('resp_1', result.responseId);
    Assert.areEqual('completed', result.status);
    Assert.areEqual(8, result.inputTokens);
    Assert.areEqual(5, result.outputTokens);
    Assert.areEqual(13, result.totalTokens);
    Assert.isTrue(result.durationMs != null && result.durationMs >= 0);
  }

  private static void expectFailure(LLMRequest req, String expected) {
    try {
      LLMService.execute(req);
      Assert.fail('Expected LLMException');
    } catch (LLMException ex) {
      Assert.isFalse(ex.getMessage().contains('private detail'));
      Assert.isFalse(ex.getMessage().contains('Authorization'));
      Assert.isFalse(ex.getMessage().contains(req?.prompt ?? 'private detail'));
      Assert.isTrue(ex.getMessage().contains(expected), 'Expected ' + expected);
    }
  }

  @IsTest
  static void httpAndTransportErrors() {
    Map<Integer, String> errors = new Map<Integer, String>{
      400 => 'HTTP 400',
      401 => 'HTTP 401). Authentication failed',
      429 => 'HTTP 429). Check rate limits',
      500 => 'HTTP 500). OpenAI server error'
    };
    for (Integer code : errors.keySet()) {
      Test.setMock(HttpCalloutMock.class, new Mock(code, 'Authorization: Bearer private detail'));
      expectFailure(sample(), errors.get(code));
    }
    Test.setMock(HttpCalloutMock.class, new Mock(0, ''));
    expectFailure(sample(), 'callout failed');
  }

  @IsTest
  static void invalidResponses() {
    for (
      String body : new List<String>{
        'private detail',
        '{}',
        'null',
        '{"status":"completed","output":[]}',
        SUCCESS.replace('"type":"reasoning"', '"bad":"private detail"'),
        SUCCESS.replace('"text":"Hello"', '"text":null')
      }
    ) {
      Test.setMock(HttpCalloutMock.class, new Mock(200, body));
      expectFailure(sample(), 'Malformed');
    }
    Test.setMock(
      HttpCalloutMock.class,
      new Mock(200, SUCCESS.replace('completed', 'incomplete'))
    );
    expectFailure(sample(), 'incomplete');
    Test.setMock(
      HttpCalloutMock.class,
      new Mock(200, SUCCESS.replace('output_text', 'refusal'))
    );
    expectFailure(sample(), 'declined');
    Test.setMock(HttpCalloutMock.class, new Mock(200, '{"status":"failed"}'));
    expectFailure(sample(), 'did not complete');
  }

  @IsTest
  static void incompleteReasons() {
    Map<String, String> reasons = new Map<String, String>{
      'max_output_tokens' => 'Increase maxOutputTokens',
      'content_filter' => 'content filtering',
      'private detail' => 'incomplete'
    };
    for (String reason : reasons.keySet()) {
      String body = '{"status":"incomplete","incomplete_details":{"reason":"' + reason + '"}}';
      Test.setMock(HttpCalloutMock.class, new Mock(200, body));
      expectFailure(sample(), reasons.get(reason));
    }
    String partial = SUCCESS.replace('"status":"completed","content"', '"status":"incomplete","content"');
    Test.setMock(HttpCalloutMock.class, new Mock(200, partial));
    expectFailure(sample(), 'message incomplete');
  }

  @IsTest
  static void missingOutput() {
    for (String body : new List<String>{
      SUCCESS.replace('"output":', '"ignored":'),
      SUCCESS.replace('"content":', '"ignored":'),
      SUCCESS.replace('output_text', 'other'),
      '{"id":"resp_1","model":"chosen","status":"completed","output":[]}'
    }) {
      Test.setMock(HttpCalloutMock.class, new Mock(200, body));
      expectFailure(sample(), 'missing output');
    }
  }

  @IsTest
  static void validationBeforeCallout() {
    Test.setMock(HttpCalloutMock.class, new Mock(200, SUCCESS));
    expectFailure(null, 'required');
    LLMRequest req = new LLMRequest();
    expectFailure(req, 'required');
    req = sample();
    req.model = ' ';
    expectFailure(req, 'required');
    req = sample();
    req.prompt = null;
    expectFailure(req, 'required');
    req = sample();
    req.provider = 'private detail';
    expectFailure(req, 'Unsupported');
    req = sample();
    req.maxOutputTokens = 0;
    expectFailure(req, 'positive');
    req = sample();
    req.temperature = 3;
    expectFailure(req, 'Temperature');
    req = sample();
    req.topP = -1;
    expectFailure(req, 'Top P');
    Assert.areEqual(0, Limits.getCallouts());
  }
}
