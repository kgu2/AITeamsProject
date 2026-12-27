String family = 'SOFTWARE_DEVELOPMENT';
String key = family + '_V1';
List<AI_Workflow__c> existing = [
  SELECT Id, Status__c
  FROM AI_Workflow__c
  WHERE Developer_Key__c = :key
  WITH USER_MODE
];
AI_Workflow__c workflow;
if (existing.isEmpty()) {
  StaticResource sample = [
    SELECT Body
    FROM StaticResource
    WHERE Name = 'AIWorkflowSample'
    LIMIT 1
  ];
  workflow = new AI_Workflow__c(
    Name = 'Software Development',
    Workflow_Key__c = family,
    Developer_Key__c = key,
    Version__c = 1,
    Status__c = 'Draft',
    Definition_JSON__c = sample.Body.toString(),
    Max_Steps__c = 20,
    Max_Retries__c = 2
  );
  insert as user workflow;
} else {
  workflow = existing[0];
}
if (workflow.Status__c == 'Draft') {
  System.debug(JSON.serialize(AIWorkflowService.validateDraft(workflow.Id)));
} else {
  System.debug(
    'Version 1 already exists outside draft status. No changes made.'
  );
}
