// Use .apex files to store anonymous Apex.
// You can execute anonymous Apex in VS Code by selecting the
//     apex text and running the command:
//     SFDX: Execute Anonymous Apex with Currently Selected Text
// You can also execute the entire file by running the command:
//     SFDX: Execute Anonymous Apex with Editor Contents

LLMRequest request = new LLMRequest();
request.provider = 'OpenAI';
request.model = 'gpt-4.1-mini';
request.instructions = 'You are a Salesforce architect.';
request.prompt = 'Explain the difference between Queueable and Batch Apex.';
request.maxOutputTokens = 2000;

LLMResponse response = LLMService.execute(request);

System.debug('Output character count = ' + response.outputText.length());
System.debug(response.totalTokens);
System.debug(response.durationMs);
