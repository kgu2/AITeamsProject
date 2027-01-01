public with sharing class OpenAIProvider implements LLMProvider {
  public LLMResponse execute(LLMRequest request) {
    if (
      request.temperature != null &&
      (request.temperature < 0 ||
      request.temperature > 2)
    ) {
      throw new LLMException('Temperature must be between 0 and 2.');
    }
    if (request.topP != null && (request.topP < 0 || request.topP > 1)) {
      throw new LLMException('Top P must be between 0 and 1.');
    }
    Map<String, Object> payload = new Map<String, Object>{
      'model' => request.model.trim(),
      'input' => request.prompt,
      'store' => false
    };
    if (request.responseFormat != null)
      payload.put(
        'text',
        new Map<String, Object>{ 'format' => request.responseFormat }
      );
    Boolean enabled = request.tools != null && !request.tools.isEmpty();
    if (enabled) {
      List<Object> tools = new List<Object>();
      for (Map<String, Object> fn : request.tools) {
        tools.add(
          new Map<String, Object>{
            'type' => 'function',
            'strict' => false,
            'name' => fn.get('name'),
            'description' => fn.get('description'),
            'parameters' => fn.get('parameters')
          }
        );
      }
      payload.put('tools', tools);
      payload.put('tool_choice', request.toolChoice ?? 'auto');
      payload.put('include', new List<String>{ 'reasoning.encrypted_content' });
      List<Object> items = new List<Object>{
        new Map<String, Object>{ 'role' => 'user', 'content' => request.prompt }
      };
      if (request.history != null)
        for (LLMRequest.Turn turn : request.history) {
          List<Object> prior = (List<Object>) JSON.deserializeUntyped(
            turn.continuation
          );
          Set<String> pending = new Set<String>();
          for (Object raw : prior) {
            Map<String, Object> item = (Map<String, Object>) raw;
            if (item.get('type') == 'function_call')
              pending.add((String) item.get('call_id'));
          }
          items.addAll(prior);
          for (LLMRequest.ToolOutput value : turn.results) {
            if (!pending.remove(value.callId))
              throw malformed();
            items.add(
              new Map<String, Object>{
                'type' => 'function_call_output',
                'call_id' => value.callId,
                'output' => value.output
              }
            );
          }
          if (!pending.isEmpty())
            throw malformed();
        }
      if (String.isNotBlank(request.notice))
        items.add(
          new Map<String, Object>{
            'role' => 'developer',
            'content' => request.notice
          }
        );
      payload.put('input', items);
    }
    if (String.isNotBlank(request.instructions))
      payload.put('instructions', request.instructions);
    if (request.maxOutputTokens != null)
      payload.put('max_output_tokens', request.maxOutputTokens);
    if (request.temperature != null)
      payload.put('temperature', request.temperature);
    if (request.topP != null)
      payload.put('top_p', request.topP);

    HttpRequest httpReq = new HttpRequest();
    httpReq.setEndpoint('callout:OpenAI/v1/responses');
    httpReq.setMethod('POST');
    httpReq.setTimeout(120000);
    httpReq.setHeader('Content-Type', 'application/json');
    String body = JSON.serialize(payload);
    if (enabled && Blob.valueOf(body).size() > 450000)
      throw new LLMException('Tool conversation exceeds request limit.');
    httpReq.setBody(body);
    HttpResponse httpRes;
    try {
      httpRes = new Http().send(httpReq);
    } catch (CalloutException ex) {
      LLMException failure = new LLMException(
        'OpenAI callout failed. Check connectivity and credential access.'
      );
      String detail = ex.getMessage().toLowerCase();
      failure.errorCode = detail.contains('connection refused') ||
        detail.contains('unknown host')
        ? 'CONNECT_FAILED'
        : 'TRANSPORT_UNCERTAIN';
      throw failure;
    }
    Integer code = httpRes.getStatusCode();
    if (code < 200 || code >= 300) {
      String message = 'OpenAI request failed (HTTP ' + code + ').';
      if (code == 401)
        message += ' Authentication failed. Check the Named Credential.';
      else if (code == 429)
        message += ' Check rate limits and available quota.';
      else if (code >= 500 && code < 600)
        message += ' OpenAI server error. Try again later.';
      LLMException failure = new LLMException(message);
      failure.errorCode = 'HTTP_' + code;
      failure.retrySeconds = AIRetryService.retryAfter(
        httpRes.getHeader('Retry-After')
      );
      throw failure;
    }
    if (enabled && httpRes.getBodyAsBlob().size() > 300000)
      throw new LLMException('Tool response exceeds size limit.');
    return parse(httpRes.getBody(), enabled);
  }

  private static LLMResponse parse(String body, Boolean enabled) {
    try {
      ApiResponse data = (ApiResponse) JSON.deserialize(
        body,
        ApiResponse.class
      );
      if (data == null || String.isBlank(data.status))
        throw malformed();
      if (data.status == 'incomplete') {
        String reason = data.incomplete_details?.reason;
        if (reason == 'max_output_tokens')
          throw new LLMException(
            'OpenAI response incomplete. Increase maxOutputTokens.'
          );
        if (reason == 'content_filter')
          throw new LLMException(
            'OpenAI response incomplete due to content filtering.'
          );
        throw new LLMException('OpenAI response incomplete.');
      }
      if (data.status != 'completed' || data.error != null) {
        throw new LLMException('OpenAI did not complete the request.');
      }
      if (String.isBlank(data.id) || String.isBlank(data.model))
        throw malformed();
      if (data.output == null)
        throw new LLMException('OpenAI response is missing output.');
      List<String> parts = new List<String>();
      LLMResponse result = new LLMResponse();
      Set<String> ids = new Set<String>();
      for (OutputItem item : data.output) {
        if (String.isBlank(item.type))
          throw malformed();
        if (item.type == 'function_call') {
          if (
            !enabled ||
            (item.status != null &&
            item.status != 'completed') ||
            String.isBlank(item.call_id) ||
            !Pattern.matches('[a-zA-Z0-9_-]{1,128}', item.call_id) ||
            !ids.add(item.call_id) ||
            String.isBlank(item.name) ||
            item.name.length() > 64 ||
            item.arguments == null ||
            item.arguments.length() > 4096
          )
            throw malformed();
          LLMResponse.ToolCall call = new LLMResponse.ToolCall();
          call.callId = item.call_id;
          call.name = item.name;
          call.arguments = item.arguments;
          result.calls.add(call);
          continue;
        }
        if (item.type != 'message')
          continue;
        if (item.status == 'incomplete')
          throw new LLMException('OpenAI message incomplete.');
        if (item.content == null)
          throw new LLMException('OpenAI message is missing output text.');
        for (ContentPart part : item.content) {
          if (part.type == 'refusal')
            throw new LLMException('OpenAI declined the request.');
          if (part.type == 'output_text') {
            if (part.text == null)
              throw malformed();
            parts.add(part.text);
          }
        }
      }
      result.outputText = String.join(parts, '');
      if (!result.calls.isEmpty()) {
        result.continuation = JSON.serialize(
          ((Map<String, Object>) JSON.deserializeUntyped(body)).get('output')
        );
      } else if (String.isBlank(result.outputText))
        throw new LLMException('OpenAI response is missing output text.');
      result.provider = 'OpenAI';
      result.responseId = data.id;
      result.status = data.status;
      result.model = data.model;
      if (data.usage != null) {
        result.inputTokens = data.usage.input_tokens;
        result.outputTokens = data.usage.output_tokens;
        result.totalTokens = data.usage.total_tokens;
        result.cachedTokens = data.usage.input_tokens_details?.cached_tokens;
      }
      return result;
    } catch (LLMException ex) {
      throw ex;
    } catch (Exception ex) {
      throw malformed();
    }
  }

  private static LLMException malformed() {
    return new LLMException('Malformed OpenAI response.');
  }

  private class ApiResponse {
    String id;
    String model;
    String status;
    IncompleteDetails incomplete_details;
    ApiError error;
    List<OutputItem> output;
    TokenUsage usage;
  }
  private class IncompleteDetails {
    String reason;
  }
  private class ApiError {
    String code;
  }
  private class OutputItem {
    String call_id;
    String name;
    String arguments;
    String type;
    String status;
    List<ContentPart> content;
  }
  private class ContentPart {
    String type;
    String text;
  }
  private class TokenUsage {
    Integer input_tokens;
    Integer output_tokens;
    Integer total_tokens;
    InputDetails input_tokens_details;
  }
  private class InputDetails {
    Integer cached_tokens;
  }
}
