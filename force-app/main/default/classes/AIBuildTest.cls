@IsTest
private class AIBuildTest {
  @TestSetup
  static void setup() {
    AIGitPublicationTest.setupWorkflow(true);
  }
  private static Id enable() {
    AI_Project__c p = [SELECT Id FROM AI_Project__c LIMIT 1];
    p.Build_Workflow_Key__c = 'test';
    update as system p;
    return p.Id;
  }
  private static Id waitingRun() {
    return [SELECT Id FROM AI_Run__c LIMIT 1].Id;
  }
  private static List<String> labels(Map<String, Object> build) {
    List<String> result = new List<String>();
    for (Object s : (List<Object>) build.get('steps')) {
      Map<String, Object> step = (Map<String, Object>) s;
      result.add(step.get('label') + ':' + step.get('state'));
    }
    return result;
  }

  @IsTest
  static void homeListsOnlyEnabledProjects() {
    Map<String, Object> data = AIBuildController.home();
    Assert.isTrue(((List<Object>) data.get('projects')).isEmpty());
    Assert.isTrue(((List<Object>) data.get('builds')).isEmpty());

    enable();
    data = AIBuildController.home();
    Map<String, Object> project = (Map<String, Object>) ((List<Object>) data.get(
      'projects'
    ))[0];
    Assert.isNull(project.get('problem'));
    Map<String, Object> build = (Map<String, Object>) ((List<Object>) data.get(
      'builds'
    ))[0];
    Assert.areEqual('Proposal', build.get('name'));
    Assert.areEqual('approval', build.get('state'));

    update as system new AI_Project__c(
      Id = (Id) project.get('id'),
      Build_Workflow_Key__c = 'missing'
    );
    project = (Map<String, Object>) ((List<Object>) AIBuildController.home()
      .get('projects'))[0];
    Assert.isNotNull(project.get('problem'));
    refused((Id) project.get('id'), 'Change it');
  }
  private static void refused(Id project, String request) {
    Integer before = [SELECT COUNT() FROM AI_Requirement__c];
    try {
      AIBuildController.start(project, request, null);
      Assert.fail('Expected a refusal');
    } catch (AuraHandledException e) {
      Assert.isTrue(String.isNotBlank(e.getMessage()));
    }
    Assert.areEqual(before, [SELECT COUNT() FROM AI_Requirement__c]);
  }
  @IsTest
  static void startsAndRetries() {
    Id project = enable();
    refused(project, ' ');
    refused(null, 'Change it');
    AIWorkflowDispatcher.simulate = true;
    Id run = AIBuildController.start(
      project,
      ' Show the owner name \nMore text',
      ' It is visible '
    );
    AI_Run__c saved = [
      SELECT
        Requirement__r.Name,
        Requirement__r.Description__c,
        Requirement__r.Acceptance_Criteria__c,
        Requirement__r.Project__c,
        Workflow__r.Workflow_Key__c
      FROM AI_Run__c
      WHERE Id = :run
    ];
    Assert.areEqual('Show the owner name', saved.Requirement__r.Name);
    Assert.areEqual(
      'Show the owner name \nMore text',
      saved.Requirement__r.Description__c
    );
    Assert.areEqual(
      'It is visible',
      saved.Requirement__r.Acceptance_Criteria__c
    );
    Assert.areEqual(project, saved.Requirement__r.Project__c);
    Assert.areEqual('TEST', saved.Workflow__r.Workflow_Key__c);
    Map<String, Object> build = AIBuildController.progress(run);
    Assert.areEqual('working', build.get('state'));
    Assert.areEqual('Build:working', labels(build)[0]);

    AIRunController.cancel(run);
    Assert.areEqual('cancelled', AIBuildController.progress(run).get('state'));
    Id again = AIBuildController.retry(run);
    Assert.areNotEqual(run, again);
    try {
      AIBuildController.retry(run);
      Assert.fail('Only the latest stopped build can be retried.');
    } catch (AuraHandledException e) {
      Assert.isTrue(String.isNotBlank(e.getMessage()));
    }
    // One request with two attempts is listed once.
    Assert.areEqual(
      2,
      ((List<Object>) AIBuildController.home().get('builds')).size()
    );
  }
  @IsTest
  static void showsApprovalAndResults() {
    Id run = waitingRun();
    Map<String, Object> build = AIBuildController.progress(run);
    Assert.areEqual('approval', build.get('state'));
    List<String> steps = labels(build);
    Assert.areEqual('Build:done', steps[0]);
    Assert.areEqual('Publish:todo', steps[steps.size() - 1]);
    Assert.isTrue(steps[steps.size() - 2].endsWith(':approval'));
    Id gate = (Id) build.get('approvalStep');
    Assert.areEqual(
      'approval',
      [SELECT Node_Type__c FROM AI_Step_Run__c WHERE Id = :gate].Node_Type__c
    );
    Map<String, Object> first = (Map<String, Object>) ((List<Object>) build.get(
      'results'
    ))[0];
    Assert.areEqual('Code changes', first.get('title'));
    Assert.isTrue(
      AIBuildController.result(run, (Id) first.get('stepId'))
        .contains('edit.md')
    );
    try {
      AIBuildController.result(run, gate);
      Assert.fail('Only agent results are shown.');
    } catch (AuraHandledException e) {
      Assert.isTrue(String.isNotBlank(e.getMessage()));
    }

    AIApprovalController.decide(
      gate,
      [SELECT Id FROM AI_Approval__c].Id,
      'reject',
      'Not needed',
      null,
      null
    );
    build = AIBuildController.progress(run);
    Assert.areEqual('rejected', build.get('state'));
    Assert.isNull(build.get('approvalStep'));
  }
  @IsTest
  static void ordersStepsFromTheWorkflow() {
    AIWorkflowDefinition d = AIWorkflowParser.parse(
      '{"schemaVersion":1,"startNode":"s","nodes":[{"id":"bad","type":"end","outcome":"Failed"},{"id":"c","type":"end","outcome":"Completed"},{"id":"b","type":"approval","transitions":{"approved":"c"}},{"id":"a","type":"agent","agentKey":"x","transitions":{"failure":"bad","success":"b"}},{"id":"s","type":"start","transitions":{"success":"a"}}]}'
    );
    List<AIWorkflowDefinition.Node> path = AIBuildService.route(d);
    Assert.areEqual(2, path.size());
    Assert.areEqual('a', path[0].id);
    Assert.areEqual('b', path[1].id);
    Assert.areEqual(80, AIBuildService.title('word '.repeat(40)).length());
  }
  @IsTest
  static void explainsWhyItStopped() {
    Assert.isTrue(why('CI_GATE_FAILED', null).contains('checks found'));
    Assert.isTrue(why('CI_TIMEOUT', null).contains('too long'));
    Assert.isTrue(why('CI_AMBIGUOUS_RUN', null).contains('confirmed'));
    Assert.isTrue(why('FORBIDDEN', null).contains('access'));
    Assert.isTrue(
      why(null, 'Workflow token budget exceeded.').contains('usage limit')
    );
    Assert.isTrue(
      why(
          null,
          'Developer correction stopped. PROPOSAL_UNAVAILABLE. Human review required.'
        )
        .contains('usable change')
    );
    Assert.isTrue(
      why('EXTERNAL_OUTCOME_UNKNOWN', null).contains('did not confirm')
    );
    Assert.isTrue(
      why(new List<String>(AIPublicationGate.guidance.keySet())[0], null)
        .contains('published')
    );
    Assert.isTrue(why(null, null).contains('Build'));
  }
  @IsTest
  static void recognizesWhatBlockedTheDeveloper() {
    // Uses the real messages, so a change to them is noticed here.
    Assert.isTrue(blocked('MISSING_DETAILS')[0].contains('missing a detail'));
    Assert.isTrue(blocked('MISSING_SOURCE')[0].contains('read in full'));
    Assert.isNull(blocked('UNSAFE_CHANGE'));
    Assert.isNull(AIBuildService.blocker(null));
  }
  private static List<String> blocked(String reason) {
    return AIBuildService.blocker(
      AIToolLoop.blocker('{"limitations":"' + reason + '"}')
    );
  }
  private static String why(String code, String detail) {
    List<String> parts = AIBuildService.explain(code, detail, 'Build');
    Assert.areEqual(2, parts.size());
    Assert.isTrue(String.isNotBlank(parts[1]));
    return parts[0];
  }
}
