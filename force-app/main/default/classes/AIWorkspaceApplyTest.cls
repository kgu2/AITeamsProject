@IsTest
private class AIWorkspaceApplyTest {
  @TestSetup
  static void setup() {
    AIWorkspaceInspectionTest.seed(true);
  }
  @IsTest
  static void applied() {
    AICiGate.Report r = AIWorkspaceInspectionTest.exercise('success');
    Assert.areEqual('COMPLETED', r.phase, JSON.serialize(r));
    AIExecutionContext c = AIExecutionContext.load(AIRunService.state(r.runId));
    Assert.areEqual(c.outputs.get('dev').versionId, r.artifactVersion);
    Assert.areEqual(c.outputs.get('dev').stepId, r.sourceStep);
    Assert.areEqual(
      AIChangeSet.hash(c.getOutput('dev')),
      r.execution.sourceHash
    );
    Assert.areEqual(c.outputs.get('inspect').stepId, r.stepId);
    Assert.areNotEqual(c.outputs.get('inspect').versionId, r.artifactVersion);
    Id version = (Id) c.metadata.get('implementationVersionId');
    Assert.areNotEqual(version, r.artifactVersion);
    ContentVersion patch = [
      SELECT VersionData, PathOnClient
      FROM ContentVersion
      WHERE Id = :version
      WITH USER_MODE
    ];
    Assert.areEqual('implementation.patch', patch.PathOnClient);
    Assert.areEqual(r.execution.diff, patch.VersionData.toString());
    Assert.areEqual(
      r.execution.implementationHash,
      AIChangeSet.hash(r.execution.diff)
    );
    Assert.areEqual(3, r.execution.files.size());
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
