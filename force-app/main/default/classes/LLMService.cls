public with sharing class LLMService {
  public static LLMResponse execute(LLMRequest request) {
    if (
      request == null ||
      String.isBlank(request.provider) ||
      String.isBlank(request.model) ||
      String.isBlank(request.prompt)
    ) {
      throw new LLMException('Provider, model and prompt are required.');
    }
    if (request.maxOutputTokens != null && request.maxOutputTokens <= 0) {
      throw new LLMException('Maximum output tokens must be positive.');
    }
    LLMProvider provider = resolve(request.provider.trim().toLowerCase());
    Long started = DateTime.now().getTime();
    LLMResponse result = provider.execute(request);
    result.durationMs = DateTime.now().getTime() - started;
    return result;
  }

  private static LLMProvider resolve(String name) {
    if (name == 'openai') {
      return new OpenAIProvider();
    }
    throw new LLMException('Unsupported LLM provider.');
  }
}
