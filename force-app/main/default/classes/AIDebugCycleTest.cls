@IsTest
private class AIDebugCycleTest {
  @TestSetup
  static void setup() {
    AIWorkspaceInspectionTest.seed(true, true, true);
  }
  static void cycle(Id run, String mode) {
    AIWorkspaceInspectionTest.advance(run, 'prepare', 0);
    AIWorkspaceInspectionTest.advance(run, 'dispatch', 0);
    AIWorkspaceInspectionTest.advance(run, 'success', 70);
    AIWorkspaceInspectionTest.advance(run, 'prepare', 72);
    AIWorkspaceInspectionTest.advance(run, 'dispatch', 73);
    AIWorkspaceInspectionTest.advance(run, mode, 220);
  }
  @IsTest
  static void corrected() {
    Id run = [SELECT Id FROM AI_Run__c LIMIT 1].Id;
    Test.startTest();
    cycle(run, 'failure');
    AIWorkspaceInspectionTest.developer(false);
    AIWorkspaceInspectionTest.developer(false);
    AIWorkspaceInspectionTest.developer(false);
    AIWorkspaceInspectionTest.developer(true);
    cycle(run, 'success');
    Test.stopTest();
    AIExecutionContext c = AIExecutionContext.load(AIRunService.state(run));
    AIDebugCycle.State s = c.debugging;
    Assert.areEqual('VALIDATED', s.reason, JSON.serialize(s));
    Assert.areEqual(1, s.revisions);
    Assert.areEqual(2, s.history.size());
    Assert.areEqual('UNIT_TEST', s.history[0].classification);
    Assert.areNotEqual(s.history[0].patchHash, s.latest().patchHash);
    Assert.areNotEqual(s.history[0].correlation, s.latest().correlation);
    Assert.areEqual(s.latest().sourceId, c.outputs.get('dev').versionId);
    Assert.areEqual(s.latest().patchId, s.verifiedVersion);
    Assert.isTrue(
      AICiGate.view(run, s.history[0].gateStep, false)
        .contains('unexpected value')
    );
    AIGitPublication.State approval = new AIGitPublication.State();
    approval.run = run;
    approval.snap = c.repository;
    approval.source = s.latest().sourceStep;
    approval.version = s.latest().sourceId;
    approval.digest = s.latest().sourceHash;
    approval.verifiedPatch = s.verifiedVersion;
    approval.patchHash = s.latest().patchHash;
    approval.validationReport = s.latest().reportId;
    approval.validationHash = s.latest().reportHash;
    Assert.areEqual(
      'Return two',
      AIGitPublication.artifact(approval).proposal.summary
    );
    approval.verifiedPatch = s.history[0].patchId;
    approval.patchHash = s.history[0].patchHash;
    try {
      AIGitPublication.artifact(approval);
      Assert.fail();
    } catch (AIChangeSet.InvalidException ex) {
      Assert.areEqual('STALE_VALIDATION', ex.getMessage());
    }
  }
  @IsTest
  static void initial() {
    Id run = [SELECT Id FROM AI_Run__c LIMIT 1].Id;
    Test.startTest();
    cycle(run, 'success');
    Test.stopTest();
    AIDebugCycle.State s = AIExecutionContext.load(AIRunService.state(run))
      .debugging;
    Assert.areEqual('VALIDATED', s.reason, JSON.serialize(s));
    Assert.areEqual(0, s.revisions);
  }
  @IsTest
  static void multiple() {
    Id run = [SELECT Id FROM AI_Run__c LIMIT 1].Id;
    Test.startTest();
    for (Integer i = 0; i < 2; i++) {
      cycle(run, 'failure');
      for (Integer j = 0; j < 4; j++)
        AIWorkspaceInspectionTest.developer(j == 3);
    }
    cycle(run, 'success');
    Test.stopTest();
    AIDebugCycle.State s = AIExecutionContext.load(AIRunService.state(run))
      .debugging;
    Assert.areEqual('VALIDATED', s.reason, JSON.serialize(s));
    Assert.areEqual(2, s.revisions);
    Assert.areEqual('Return three', s.latest().explanation);
  }
  @IsTest
  static void guards() {
    Id run = [SELECT Id FROM AI_Run__c LIMIT 1].Id;
    AIExecutionContext c = AIExecutionContext.load(AIRunService.state(run));
    AIDebugCycle.State s = c.debugging;
    c.developerResponse = AIRemediation.file(s.latest().responseId);
    for (
      String change : new List<String>{
        'probe.js',
        'other.js',
        'probe.test.js',
        'test.js'
      }
    ) {
      try {
        AIDebugCycle.protect(
          c,
          AIChangeSet.parse(c.developerResponse.replace('probe.js', change))
        );
        Assert.fail();
      } catch (AIChangeSet.InvalidException ex) {
        Assert.areEqual(
          change == 'probe.js'
            ? 'REPEATED_CORRECTION'
            : 'CORRECTION_SCOPE_DENIED',
          ex.getMessage()
        );
      }
    }
    AIDebugCycle.Attempt a = new AIDebugCycle.Attempt();
    a.ordinal = 2;
    a.classification = 'BUILD';
    a.fingerprint = 'same';
    s.latest().fingerprint = 'same';
    Assert.areEqual(
      'REPEATED_FAILURE',
      AIDebugCycle.decision(s, a, false, false)
    );
    Assert.areEqual('CANCELLED', AIDebugCycle.decision(s, a, true, false));
    Assert.areEqual(
      'EXECUTION_BUDGET',
      AIDebugCycle.decision(s, a, false, true)
    );
    s.revisions = 3;
    Assert.areEqual(
      'REVISION_LIMIT',
      AIDebugCycle.decision(s, a, false, false)
    );
    AIWorkflowDefinition.Node gate = c.workflow.getNode(s.gate);
    gate.config.put('revisionLimit', 1);
    Assert.areEqual(1, AIDebugCycle.configure(c.workflow, gate).cap);
    gate.config.put('validation', 'syntax,?unit');
    try {
      AIDebugCycle.configure(c.workflow, gate);
      Assert.fail();
    } catch (AIChangeSet.InvalidException ex) {
      Assert.areEqual('DEBUG_POLICY', ex.getMessage());
    }
  }
  @IsTest
  static void classifications() {
    AIDebugCycle.Attempt a = new AIDebugCycle.Attempt();
    Assert.areEqual(
      'AUTHORIZATION',
      AIDebugCycle.classify(a, 'FORBIDDEN', null, null)
    );
    Assert.areEqual(
      'INFRASTRUCTURE',
      AIDebugCycle.classify(a, 'SERVER_ERROR', null, null)
    );
    Assert.areEqual(
      'TIMEOUT',
      AIDebugCycle.classify(a, 'CI_TIMEOUT', null, null)
    );
    Assert.areEqual(
      'INVALID_ARTIFACT',
      AIDebugCycle.classify(a, 'VALIDATION_MISMATCH', null, null)
    );
    AIWorkspaceValidation.Operation op = new AIWorkspaceValidation.Operation();
    List<AIWorkspaceValidation.Operation> ops = new List<AIWorkspaceValidation.Operation>{
      op
    };
    for (
      String status : new List<String>{
        'skipped',
        'unsupported',
        'timeout',
        'infrastructure'
      }
    ) {
      op.status = status;
      Assert.areEqual(
        status.toUpperCase(),
        AIDebugCycle.classify(a, 'VALIDATION_INCOMPLETE', ops, null)
      );
    }
    op.status = 'failed';
    op.operation = 'syntax';
    op.exitCode = 1;
    op.stdout = '';
    op.stderr = 'Cannot find module';
    Assert.areEqual(
      'MISSING_DEPENDENCY_OR_CONFIGURATION',
      AIDebugCycle.classify(a, 'VALIDATION_FAILED', ops, null)
    );
    Assert.isNull(a.fingerprint);
  }
  @IsTest
  static void recovered() {
    Id run = [SELECT Id FROM AI_Run__c LIMIT 1].Id;
    Test.startTest();
    AIWorkspaceInspectionTest.advance(run, 'prepare', 0);
    Test.stopTest();
    AIExecutionContext before = AIExecutionContext.load(
      AIRunService.state(run)
    );
    Assert.areEqual('DISPATCHING', before.ci.phase);
    AIWorkflowDispatcher.simulate = true;
    AIWorkflowDispatcher.testTime = System.now().addMinutes(7);
    AIRecoveryService.recover(run);
    AIRecoveryService.recover(run);
    AIExecutionContext resumed = AIExecutionContext.load(
      AIRunService.state(run)
    );
    Assert.areEqual('WAITING_FOR_RUN', resumed.ci.phase);
    Assert.areEqual(before.ci.correlation, resumed.ci.correlation);
    Assert.areEqual(0, resumed.debugging.revisions);
    Assert.areEqual(1, resumed.debugging.history.size());
  }
  @IsTest
  static void cancelled() {
    Id run = [SELECT Id FROM AI_Run__c LIMIT 1].Id;
    AIWorkflowDispatcher.simulate = true;
    AICancellationService.cancel(run);
    AIRecoveryService.recover(run);
    AIWorkflowDispatcher.claim(run, run);
    Assert.areEqual('Cancelled', AIRunService.state(run).Status__c);
  }
  @IsTest
  static void wrongEvidence() {
    Id run = [SELECT Id FROM AI_Run__c LIMIT 1].Id;
    Test.startTest();
    cycle(run, 'wrongHash');
    Test.stopTest();
    AIDebugCycle.State s = AIExecutionContext.load(AIRunService.state(run))
      .debugging;
    Assert.areEqual('INVALID_ARTIFACT', s.reason);
    Assert.areEqual(0, s.revisions);
    Assert.isNull(s.verifiedVersion);
  }
}
