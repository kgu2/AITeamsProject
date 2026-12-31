@IsTest
public class AIQualityGateTest {
  @TestSetup
  static void setup() {
    AIWorkspaceInspectionTest.seed(true, true, true, true);
  }
  public static String plan() {
    AIChangeSet p = AIChangeSet.parse(AIGitPublicationTest.proposal());
    p.files.clear();
    AIChangeSet.Change file = new AIChangeSet.Change();
    file.operation = 'CREATE';
    file.path = 'qa/TC1.json';
    file.content = '{"caseId":"TC1","criterion":"AC1","description":"Return one","preconditions":"Clean checkout","steps":"Read default export","expectedJson":"1","inputJson":"[]","modulePath":"probe.js","capability":"module","testType":"functional","priority":"High","severity":"Major","recommendation":"Correct export and add regression"}';
    p.files.add(file);
    return JSON.serialize(p);
  }
  static AIExecutionContext runQA(String mode) {
    Id run = [SELECT Id FROM AI_Run__c LIMIT 1].Id;
    Test.startTest();
    AIWorkspaceInspectionTest.advance(run, 'prepare', 0);
    AIWorkspaceInspectionTest.advance(run, 'dispatch', 0);
    AIWorkspaceInspectionTest.advance(run, 'success', 70);
    AIWorkspaceInspectionTest.advance(run, 'prepare', 72);
    AIWorkspaceInspectionTest.advance(run, 'dispatch', 73);
    AIWorkspaceInspectionTest.advance(run, 'success', 220);
    for (Integer i = 0; i < 4; i++)
      AIWorkspaceInspectionTest.developer(i == 3);
    AIWorkspaceInspectionTest.advance(run, 'prepare', 230);
    if (mode != 'recover') {
      AIWorkspaceInspectionTest.advance(run, 'dispatch', 231);
      AIWorkspaceInspectionTest.advance(run, mode, 305);
    }
    Test.stopTest();
    return AIExecutionContext.load(AIRunService.state(run));
  }
  @IsTest
  static void recovered() {
    AIExecutionContext c = runQA('recover');
    Assert.areEqual('DISPATCHING', c.ci.phase);
    AIWorkflowDispatcher.simulate = true;
    AIWorkflowDispatcher.testTime = System.now().addMinutes(12);
    AIRecoveryService.recover(c.runId);
    AIRecoveryService.recover(c.runId);
    AIExecutionContext resumed = AIExecutionContext.load(
      AIRunService.state(c.runId)
    );
    Assert.areEqual('WAITING_FOR_RUN', resumed.ci.phase);
    Assert.areEqual(c.ci.correlation, resumed.ci.correlation);
    Assert.areEqual(c.qa.assessment.testVersion, resumed.ci.plan.testVersion);
    Assert.areEqual(0, Limits.getCallouts());
  }
  @IsTest
  static void passed() {
    AIExecutionContext c = runQA('success');
    Assert.areEqual('Passed', c.qa.outcome, JSON.serialize(c.qa));
    Assert.areEqual('done', c.currentNode);
    Assert.areEqual(
      c.debugging.verifiedVersion,
      c.qa.assessment.implementationVersion
    );
    Assert.isTrue(
      AIDebugCycle.read(c.qa.assessment.testVersion, c.qa.assessment.testHash)
        .contains('TC1')
    );
    Assert.isTrue(
      AICiGate.view(c.runId, c.outputs.get('verify').stepId, false)
        .contains('Passed')
    );
    Assert.isTrue(
      AICiGate.view(c.runId, c.outputs.get('inspect').stepId, false)
        .contains('probe.js')
    );
    AIGitPublication.State s = new AIGitPublication.State();
    s.qaReport = c.qa.reportId;
    s.qaHash = c.qa.reportHash;
    s.run = c.runId;
    s.snap = c.repository;
    s.source = c.outputs.get('dev').stepId;
    s.digest = c.outputs.get('dev').proposalHash;
    s.version = c.outputs.get('dev').versionId;
    AIQualityGate.verifyApproval(s);
    s.digest = 'f'.repeat(64);
    try {
      AIQualityGate.verifyApproval(s);
      Assert.fail();
    } catch (AIChangeSet.InvalidException e) {
      Assert.areEqual('STALE_QA', e.getMessage());
    }
  }
  @IsTest
  static void failed() {
    AIExecutionContext c = runQA('failure');
    Assert.areEqual('Failed', c.qa.outcome);
    Assert.areEqual(1, c.qa.assessment.failed);
    Assert.isNull(c.currentNode);
    Assert.areEqual(0, c.debugging.revisions);
    Assert.isTrue(c.getOutput('verify').contains('Major'));
  }
  @IsTest
  static void stale() {
    AIExecutionContext c = runQA('staleQA');
    Assert.areEqual('Blocked', c.qa.outcome);
    Assert.isNull(c.currentNode);
  }
  @IsTest
  static void policies() {
    AIExecutionContext c = AIExecutionContext.load(
      AIRunService.state([SELECT Id FROM AI_Run__c LIMIT 1].Id)
    );
    for (
      String invalid : new List<String>{
        plan().replace('qa/TC1.json', 'probe.js'),
        plan().replace('AC1', 'AC2'),
        plan().replace('CREATE', 'DELETE'),
        plan().replace('probe.js', 'other.js')
      }
    ) {
      try {
        AIQualityGate.generate(c, new AIQualityGate.Assessment(), invalid);
        Assert.fail();
      } catch (AIChangeSet.InvalidException ok) {
        Assert.isNotNull(ok.getMessage());
      }
    }
    AIChangeSet tests = AIChangeSet.parse(plan());
    AIChangeSet.Change extra = new AIChangeSet.Change();
    extra.operation = 'CREATE';
    extra.path = 'qa/TC2.json';
    extra.content = tests.files[0]
      .content.replace('TC1', 'TC2')
      .replace('"[]"', '"[-1]"')
      .replace('{', '{"supplemental":true,');
    tests.files.add(extra);
    AIQualityGate.Assessment generated = new AIQualityGate.Assessment();
    AIQualityGate.generate(c, generated, JSON.serialize(tests));
    Assert.areEqual(2, generated.cases.size());
    AIQualityGate.Assessment a = new AIQualityGate.Assessment();
    AIQualityGate.generate(
      c,
      a,
      plan()
        .replace('"module"', '"browser"')
        .replace('module\\\"', 'browser\\\"')
    );
    AICiGate.Report r = new AICiGate.Report();
    r.execution = new AIWorkspaceInspection.Result();
    r.execution.validation = new AIWorkspaceValidation.Evidence();
    AIWorkspaceValidation.Operation op = new AIWorkspaceValidation.Operation();
    op.status = 'unsupported';
    op.operation = 'qa1';
    op.stdout = '';
    op.stderr = 'Unavailable';
    r.execution.validation.operations = new List<AIWorkspaceValidation.Operation>{
      op
    };
    AIQualityGate.assess(a, r, new AINodeResult('success'));
    Assert.areEqual('Blocked', a.outcome);
    Assert.areEqual(1, a.unsupported);
    c.requirement.Acceptance_Criteria__c += '\nCheck browser';
    c.currentNode = c.qa.planner;
    AINodeResult invalidPlan = new AINodeResult('success');
    invalidPlan.output.text = plan();
    AIQualityGate.prepare(c, invalidPlan);
    Assert.areEqual('Blocked', c.qa.outcome);
    Assert.areEqual('Not Tested', c.qa.assessment.cases[1].status);
    try {
      AIQualityGate.generate(c, new AIQualityGate.Assessment(), plan());
      Assert.fail();
    } catch (AIChangeSet.InvalidException expected) {
      Assert.areEqual('QA_INVALID_PLAN', expected.getMessage());
    }
  }
}
