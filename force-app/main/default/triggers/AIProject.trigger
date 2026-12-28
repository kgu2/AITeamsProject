trigger AIProject on AI_Project__c(before insert, before update) {
  AIProjectGitHubService.beforeWrite(Trigger.new, Trigger.oldMap);
}
