trigger AIAgentTools on AI_Agent__c(before insert, before update) {
  AIToolRegistry.validateAssignments(Trigger.new, Trigger.oldMap);
}
