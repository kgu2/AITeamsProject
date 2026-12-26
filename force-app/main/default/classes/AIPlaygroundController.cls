public with sharing class AIPlaygroundController {
  private static final String DEFAULT_MODEL = 'gpt-6-luna';
  private static final String SAMPLING_MODEL = 'gpt-4.1-mini';

  @AuraEnabled
  public static AIPlaygroundResponse executePrompt(
    String userPrompt,
    String systemPrompt,
    String model,
    Integer maxOutputTokens,
    Decimal temperature,
    Decimal topP
  ) {
    if (String.isBlank(userPrompt))
      throw handled('Enter a prompt.');
    if (
      userPrompt.length() > 32000 ||
      (systemPrompt != null &&
      systemPrompt.length() > 8000)
    )
      throw handled(
        'Limit the user prompt to 32,000 characters and system prompt to 8,000.'
      );
    if (model != null && model.length() > 64)
      throw handled('Select a supported Playground model.');

    LLMRequest request = new LLMRequest();
    request.provider = 'OpenAI';
    request.model = String.isBlank(model) ? DEFAULT_MODEL : model.trim();
    request.maxOutputTokens = maxOutputTokens ?? 2000;
    if (
      !request.model.equals(DEFAULT_MODEL) &&
      !request.model.equals(SAMPLING_MODEL)
    )
      throw handled('Select a supported Playground model.');
    if (request.maxOutputTokens < 16 || request.maxOutputTokens > 8192)
      throw handled('Choose an output limit between 16 and 8,192 tokens.');
    if (
      (temperature != null || topP != null) &&
      !request.model.equals(SAMPLING_MODEL)
    )
      throw handled('Omit temperature and top P for this model.');

    request.prompt = userPrompt;
    request.instructions = systemPrompt;
    request.temperature = temperature;
    request.topP = topP;
    try {
      return new AIPlaygroundResponse(LLMService.execute(request));
    } catch (LLMException ex) {
      // The provider and service emit sanitized messages only.
      throw handled(ex.getMessage());
    } catch (Exception ex) {
      throw handled(
        'Unable to run the prompt. Try again or contact your administrator.'
      );
    }
  }

  private static AuraHandledException handled(String message) {
    AuraHandledException error = new AuraHandledException(message);
    error.setMessage(message);
    return error;
  }
}
