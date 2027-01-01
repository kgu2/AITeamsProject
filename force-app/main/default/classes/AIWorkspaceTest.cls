@IsTest
private class AIWorkspaceTest {
  @TestSetup
  static void setup() {
    for (
      String key : new List<String>{
        'business_analyst',
        'solution_architect',
        'inactive'
      }
    ) {
      insert new AI_Agent__c(
        Name = key,
        Agent_Key__c = key,
        Provider__c = 'OpenAI',
        System_Prompt__c = 'Private',
        Is_Active__c = key != 'inactive'
      );
    }
  }
  private static String token(Id id) {
    return (String) AIWorkflowController.editor(id).get('revision');
  }
  @IsTest
  static void drafts() {
    AI_Workflow__c w = AIWorkflowTest.draft();
    w.Status__c = 'Published';
    w.Version__c = 8;
    Id id = AIWorkflowController.saveDraft(w, null);
    Map<String, Object> data = AIWorkflowController.workspace();
    List<AI_Agent__c> agents = (List<AI_Agent__c>) data.get('agents');
    Assert.areEqual(2, agents.size());
    Assert.isFalse(
      agents[0].getPopulatedFieldsAsMap().containsKey('System_Prompt__c')
    );
    Assert.areEqual(1, ((List<AI_Workflow__c>) data.get('workflows')).size());
    AI_Workflow__c saved = AIWorkflowController.getWorkflow(id);
    Assert.areEqual('Draft', saved.Status__c);
    Assert.areEqual('TEST_V1', saved.Developer_Key__c);
    String rev = token(id);
    saved.Name = 'Edited';
    AIWorkflowController.saveDraft(saved, rev);
    try {
      AIWorkflowController.saveDraft(saved, rev);
      Assert.fail();
    } catch (AuraHandledException e) {
      Assert.isNotNull(e.getMessage());
    }
    Assert.areEqual('Edited', AIWorkflowController.getWorkflow(id).Name);
    saved.Definition_JSON__c = '{';
    try {
      AIWorkflowController.saveDraft(saved, token(id));
      Assert.fail();
    } catch (AuraHandledException e) {
      Assert.isNotNull(e.getMessage());
    }
    Assert.isFalse(AIWorkflowController.validateDefinition('{', 20, 2).isValid);
    Assert.isTrue(
      AIWorkflowController.validateDefinition(w.Definition_JSON__c, 20, 2)
        .isValid
    );
  }
  @IsTest
  static void lifecycle() {
    AIWorkflowTest.grant();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      AI_Workflow__c draft = AIWorkflowTest.draft();
      Id id = AIWorkflowController.saveDraft(draft, null);
      String rev = token(id);
      update new AI_Workflow__c(Id = id, Max_Steps__c = 1);
      try {
        AIWorkflowController.publishReviewed(id, rev);
        Assert.fail();
      } catch (AuraHandledException e) {
        Assert.isNotNull(e.getMessage());
      }
      Assert.isFalse(
        AIWorkflowController.publishReviewed(id, token(id)).isValid
      );
      update new AI_Workflow__c(Id = id, Max_Steps__c = 20);
      Assert.isTrue(
        AIWorkflowController.publishReviewed(id, token(id)).isValid
      );
      draft.Id = id;
      try {
        AIWorkflowController.saveDraft(draft, token(id));
        Assert.fail();
      } catch (AuraHandledException e) {
        Assert.isNotNull(e.getMessage());
      }
      Id copy = AIWorkflowController.createDraftVersion(id);
      Assert.areEqual(2, AIWorkflowController.getWorkflow(copy).Version__c);
      AIWorkflowController.archiveWorkflow(id);
      Assert.areEqual(
        'Archived',
        AIWorkflowController.getWorkflow(id).Status__c
      );
      Assert.areEqual(
        draft.Definition_JSON__c.trim().replace('\r', ''),
        AIWorkflowController.getWorkflow(id)
          .Definition_JSON__c.trim()
          .replace('\r', '')
      );
    }
  }
}
