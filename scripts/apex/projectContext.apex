// Set to a specific project ID to override the most recently modified connected project.
Id selectedProject = null;
if (selectedProject == null) {
  List<AI_Project__c> projects = [
    SELECT Id FROM AI_Project__c
    WHERE GitHub_Enabled__c = true AND GitHub_Connection_Status__c = 'Connected'
    WITH USER_MODE ORDER BY LastModifiedDate DESC LIMIT 1
  ];
  if (!projects.isEmpty()) selectedProject = projects[0].Id;
}
if (selectedProject != null) {
  AIProjectContextService.Result ctx = AIProjectContextService.retrieve(selectedProject);
  System.debug(LoggingLevel.INFO, JSON.serialize(new Map<String,Object>{
    'projectId' => ctx.projectId, 'status' => ctx.status, 'commitSha' => ctx.commitSha,
    'path' => ctx.instructionPath, 'characters' => ctx.instructionContent?.length(),
    'warnings' => ctx.warnings
  }));
} else {
  System.debug('No connected project available.');
}
