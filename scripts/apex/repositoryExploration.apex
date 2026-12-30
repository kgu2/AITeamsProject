// Run as an authorized user with an active reader assigned all three tools.
// Replace both values for a different project or verification reader.
String readerKey = 'step62_verification_reader';
Id projectId = 'a1Gaj0000GcIFk5EQG';
Id agentId = [SELECT Id FROM AI_Agent__c WHERE Agent_Key__c = :readerKey AND Is_Active__c = true WITH USER_MODE LIMIT 1].Id;
AIToolTypes.Context ctx = new AIToolTypes.Context(agentId, projectId);
String ref;
String selected;
for (String name : new List<String>{'list_files','read_file','search_code'}) {
  Map<String,Object> args = new Map<String,Object>();
  if (name == 'read_file') args.put('path',selected);
  if (name == 'search_code') args.put('query',selected);
  AIToolTypes.Result result = AIToolExecutor.execute(ctx,new AIToolTypes.Request(name,args));
  System.debug(name+' success='+result.success+' error='+result.errorCode+' truncated='+result.truncated);
  if (!result.success) break;
  Map<String,Object> data = (Map<String,Object>)result.output;
  if (ref == null) ref = (String)data.get('commitSha');
  Assert.areEqual(ref,data.get('commitSha'),'Branch moved during standalone checks. Retry.');
  if (name == 'list_files') {
    List<Object> entries = (List<Object>)data.get('entries');
    System.debug('commit='+ref+' entries='+entries.size());
    for (Object item : entries) {
      Map<String,String> entry = (Map<String,String>)item;
      String path = entry.get('path');
      if (entry.get('type') == 'file' && path.length() <= 128 && Pattern.matches('(?i).+\\.(md|txt|cls|js|py)',path)) {
        selected = path;
        if (path == 'README.md') break;
      }
    }
    Assert.isNotNull(selected,'No suitable text file in root. Use list_files with a directory.');
  } else if (name == 'read_file') {
    System.debug('characters='+((AIGitHubService.FileContent)data.get('file')).content.length());
  } else {
    List<Object> hits = (List<Object>)data.get('matches');
    System.debug('matches='+hits.size()+' scanned='+data.get('filesScanned'));
    Assert.isTrue(!hits.isEmpty(),'Expected the selected path to match.');
  }
}
