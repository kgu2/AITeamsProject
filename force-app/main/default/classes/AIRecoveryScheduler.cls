public with sharing class AIRecoveryScheduler implements Schedulable {
  public void execute(SchedulableContext ctx) {
    AIRecoveryService.sweep();
  }
}
