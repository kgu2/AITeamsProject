@IsTest
private class AICiMonitorTest {
  @TestSetup
  static void setup() {
    AIGitPublicationTest.setupWorkflow(true, 'MONITOR_EXISTING_RUN');
  }
  @IsTest
  static void push() {
    Id run = AICiTest.prepare('monitor', null);
    AICiGate.Report r = AICiTest.complete(run, 'push', 'success', 75);
    Assert.areEqual(2, r.polls);
    Assert.areEqual('success', r.conclusion);
  }
}
