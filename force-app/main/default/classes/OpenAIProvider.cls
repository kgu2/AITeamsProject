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
    httpReq.setBody(JSON.serialize(payload));
    HttpResponse httpRes;
    try {
      httpRes = new Http().send(httpReq);
    } catch (CalloutException ex) {
      throw new LLMException(
        'OpenAI callout failed. Check connectivity and credential access.'
      );
    }
    Integer code = httpRes.getStatusCode();
    if (code < 200 || code >= 300) {
      throw new LLMException('OpenAI request failed (HTTP ' + code + ').');
    }
    return parse(httpRes.getBody());
  }

  private static LLMResponse parse(String body) {
    try {
      ApiResponse data = (ApiResponse) JSON.deserialize(
        body,
        ApiResponse.class
      );
      if (data == null || String.isBlank(data.status))
        throw malformed();
      if (data.status == 'incomplete') {
        throw new LLMException(
          'OpenAI response incomplete. Check output limits or content filtering.'
        );
      }
      if (data.status != 'completed' || data.error != null) {
        throw new LLMException('OpenAI did not complete the request.');
      }
      if (
        String.isBlank(data.id) ||
        String.isBlank(data.model) ||
        data.output == null
      )
        throw malformed();
      List<String> parts = new List<String>();
      for (OutputItem item : data.output) {
        if (String.isBlank(item.type))
          throw malformed();
        if (item.type != 'message')
          continue;
        if (item.status == 'incomplete')
          throw new LLMException('OpenAI message incomplete.');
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
      LLMResponse result = new LLMResponse();
      result.outputText = String.join(parts, '');
      if (String.isBlank(result.outputText))
        throw malformed();
      result.provider = 'OpenAI';
      result.responseId = data.id;
      result.status = data.status;
      result.model = data.model;
      if (data.usage != null) {
        result.inputTokens = data.usage.input_tokens;
        result.outputTokens = data.usage.output_tokens;
        result.totalTokens = data.usage.total_tokens;
      }
      return result;
    } catch (LLMException ex) {
      throw ex;
    } catch (Exception ex) {
      throw malformed();
    }
  }

  private static LLMException malformed() {
    return new LLMException(
      'Malformed OpenAI response or missing output text.'
    );
  }

  private class ApiResponse {
    String id;
    String model;
    String status;
    ApiError error;
    List<OutputItem> output;
    TokenUsage usage;
  }
  private class ApiError {
    String code;
  }
  private class OutputItem {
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
  }
}
