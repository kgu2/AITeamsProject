// Schedules the monthly cleanup of old working Files. Safe to run again.
String name = 'AgentOps file cleanup';
String cron = '0 30 3 1 * ?';
List<CronTrigger> existing = [
  SELECT Id, CronExpression, State
  FROM CronTrigger
  WHERE
    CronJobDetail.Name = :name
    AND State NOT IN ('DELETED', 'COMPLETE', 'ERROR')
];
if (existing.isEmpty()) {
  System.debug(
    'Cleanup job ' + System.schedule(name, cron, new AIFileCleanup())
  );
} else {
  Assert.areEqual(1, existing.size());
  Assert.areEqual(cron, existing[0].CronExpression);
  System.debug(
    'Existing cleanup job ' + existing[0].Id + ' ' + existing[0].State
  );
}
