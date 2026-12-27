String name = 'AgentOps workflow reconciliation';
String cron = '0 0 * * * ?';
List<CronTrigger> existing = [
  SELECT Id, CronExpression, State
  FROM CronTrigger
  WHERE
    CronJobDetail.Name = :name
    AND State NOT IN ('DELETED', 'COMPLETE', 'ERROR')
];
if (existing.isEmpty()) {
  System.debug(
    'Recovery job ' + System.schedule(name, cron, new AIRecoveryScheduler())
  );
} else {
  Assert.areEqual(1, existing.size());
  Assert.areEqual(cron, existing[0].CronExpression);
  System.debug(
    'Existing recovery job ' + existing[0].Id + ' ' + existing[0].State
  );
}
