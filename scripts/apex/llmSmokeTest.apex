// Run manually in agentops-dev. This makes one billable request.
LLMRequest request = new LLMRequest();
request.provider = 'OpenAI';
request.model = 'gpt-6-luna';
request.prompt = 'Reply with exactly AGENTOPS_OK';
request.maxOutputTokens = 512;
LLMResponse result = LLMService.execute(request);
Assert.isTrue(
  result.outputText.trim().equals('AGENTOPS_OK'),
  'Unexpected smoke test response.'
);
System.debug(
  'AgentOps smoke test passed. Tokens=' +
    result.totalTokens +
    ', ms=' +
    result.durationMs
);
