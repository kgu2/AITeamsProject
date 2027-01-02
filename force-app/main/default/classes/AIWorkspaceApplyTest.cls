@IsTest
private class AIWorkspaceApplyTest {
  @TestSetup
  static void setup() {
    AIWorkspaceInspectionTest.seed(AIWorkspaceInspectionTest.CHECKS);
  }
  @IsTest
  static void applied() {
    Id run = [SELECT Id FROM AI_Run__c LIMIT 1].Id;
    Test.startTest();
    AIWorkspaceInspectionTest.advance(run, 'prepare', 0);
    AIWorkspaceInspectionTest.advance(run, 'dispatch', 0);
    AIWorkspaceInspectionTest.advance(run, 'success', 70);
    Test.stopTest();
    // The step stays open and continues with the checks of the applied files.
    AIExecutionContext c = AIExecutionContext.load(AIRunService.state(run));
    Assert.areEqual('inspect', c.currentNode);
    Assert.isFalse(c.outputs.containsKey('inspect'));
    AICiGate.Report r = c.ci;
    Assert.areEqual('VALIDATING', r.phase, JSON.serialize(r));
    Assert.areEqual(new List<Long>{ 700 }, r.earlierRuns);
    Assert.areEqual(c.outputs.get('dev').versionId, r.artifactVersion);
    Assert.areEqual(c.outputs.get('dev').stepId, r.sourceStep);
    Assert.areEqual(AIChangeSet.hash(c.getOutput('dev')), r.sourceHash);
    Assert.areEqual(new List<String>{ 'syntax', 'unit' }, r.plan.operations);
    Assert.areEqual(r.stepId, r.plan.stepId);
    ContentVersion patch = [
      SELECT Title, VersionData, PathOnClient
      FROM ContentVersion
      WHERE Id = :r.plan.versionId
      WITH USER_MODE
    ];
    Assert.areEqual('Verified implementation', patch.Title);
    Assert.areEqual('implementation.patch', patch.PathOnClient);
    Assert.areEqual(
      r.plan.implementationHash,
      AIChangeSet.hash(patch.VersionData.toString())
    );
  }
  private static void denied(String mode, String problem) {
    AICiGate.Report r = AIWorkspaceInspectionTest.exercise(mode);
    Assert.areEqual(problem, r.problem);
    Assert.isNull(r.execution);
    Assert.areEqual(
      0,
      [
        SELECT COUNT()
        FROM ContentVersion
        WHERE Title = 'Verified implementation'
      ]
    );
  }
  @IsTest
  static void wrongSource() {
    denied('badSource', 'CI_SOURCE_MISMATCH');
  }
  @IsTest
  static void wrongPatch() {
    denied('badPatch', 'CI_PATCH_INVALID');
  }
  @IsTest
  static void wrongManifest() {
    denied('badManifest', 'CI_MANIFEST_INVALID');
  }
}
