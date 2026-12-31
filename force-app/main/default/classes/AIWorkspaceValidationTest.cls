@IsTest
private class AIWorkspaceValidationTest {
  @TestSetup
  static void setup() {
    AIWorkspaceInspectionTest.seed(true, true);
  }
  static AICiGate.Report execute(String mode) {
    Id run = [SELECT Id FROM AI_Run__c LIMIT 1].Id;
    Test.startTest();
    AIWorkspaceInspectionTest.advance(run, 'prepare', 0);
    AIWorkspaceInspectionTest.advance(run, 'dispatch', 0);
    AIWorkspaceInspectionTest.advance(run, 'success', 70);
    AIWorkspaceInspectionTest.advance(run, 'prepare', 72);
    AIWorkspaceInspectionTest.advance(run, 'dispatch', 73);
    AIWorkspaceInspectionTest.advance(run, 'queued', 150);
    AIWorkspaceInspectionTest.advance(run, mode, 220);
    Test.stopTest();
    AIExecutionContext c = AIExecutionContext.load(AIRunService.state(run));
    Assert.isNotNull(c.outputs.get('inspect')?.versionId, JSON.serialize(c.ci));
    AICiGate.Report r = (AICiGate.Report) JSON.deserialize(
      c.getOutput('inspect'),
      AICiGate.Report.class
    );
    Assert.isNotNull(r.plan.applicationReport);
    Assert.areEqual(
      String.valueOf(r.plan.versionId),
      c.metadata.get('implementationVersionId')
    );
    Assert.areEqual(702, r.externalId);
    Assert.isTrue(r.earlierRuns.contains(700L));
    return r;
  }
  @IsTest
  static void verified() {
    AICiGate.Report r = execute('success');
    Assert.areEqual('COMPLETED', r.phase, JSON.serialize(r));
    Assert.areEqual(2, r.execution.validation.operations.size());
    Assert.areEqual(
      r.plan.implementationHash,
      AIChangeSet.hash(r.execution.diff)
    );
    AIExecutionContext c = AIExecutionContext.load(AIRunService.state(r.runId));
    Assert.isTrue(AIWorkspaceValidation.request(c, 'unit').success);
  }
  @IsTest
  static void failure() {
    AICiGate.Report r = execute('failure');
    Assert.areEqual('VALIDATION_FAILED', r.problem);
    Assert.areEqual(1, r.execution.validation.operations[1].exitCode);
  }
  @IsTest
  static void mismatch() {
    Assert.areEqual('VALIDATION_MISMATCH', execute('wrongHash').problem);
  }
  @IsTest
  static void falsePass() {
    Assert.areEqual('VALIDATION_STATUS', execute('falsePass').problem);
  }
  @IsTest
  static void requests() {
    AIExecutionContext c = AIExecutionContext.load(
      AIRunService.state([SELECT Id FROM AI_Run__c LIMIT 1].Id)
    );
    c.currentNode = 'dev';
    Assert.isTrue(AIWorkspaceValidation.request(c, 'lint').success);
    Assert.isFalse(AIWorkspaceValidation.request(c, 'build').success);
    Assert.isFalse(AIWorkspaceValidation.request(null, 'build').success);
    Assert.areEqual(
      new List<String>{ 'syntax', 'lint' },
      AIWorkspaceValidation.selected('syntax,?lint', c.metadata)
    );
    for (
      String policy : new List<String>{
        'unit,unit',
        '?unit',
        'npm test',
        'unit,install'
      }
    ) {
      try {
        AIWorkspaceValidation.selected(policy, c.metadata);
        Assert.fail();
      } catch (AIChangeSet.InvalidException expected) {
        Assert.areEqual('VALIDATION_POLICY', expected.getMessage());
      }
    }
  }
}
