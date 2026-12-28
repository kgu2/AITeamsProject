// Use a dedicated active reader with all six tools and an active agent with none.
// Supply trusted Salesforce record IDs here. Never pass model-generated IDs.
Id readerId = 'READER_AGENT_ID';
Id deniedId = 'NO_TOOLS_AGENT_ID';
Id projectId = 'VERIFIED_PROJECT_ID';
Assert.areNotEqual(readerId, deniedId);
System.debug('Registered tools ' + AIToolRegistry.registered().size());
System.debug('Authorized tools ' + AIToolRegistry.authorized(readerId).size());
for (Map<String, Object> fn : AIToolRegistry.functions(readerId)) {
  System.debug('Function ' + fn.get('name') + ' parameters ' + JSON.serialize(fn.get('parameters')));
}
AIToolTypes.Context ctx = new AIToolTypes.Context(readerId, projectId);
Map<String, Object> none = new Map<String, Object>();
for (String name : new List<String>{
  'github_get_repository', 'github_list_branches', 'github_get_branch',
  'github_list_directory', 'github_read_file', 'github_get_repository_tree'
}) {
  Map<String, Object> args = name == 'github_read_file'
    ? new Map<String, Object>{'path' => 'README.md'}
    : none;
  AIToolTypes.Result r = AIToolExecutor.execute(ctx, new AIToolTypes.Request(name, args));
  System.debug(name + ' success=' + r.success + ' code=' + r.errorCode +
    ' truncated=' + r.truncated + ' retryable=' + r.retryable + ' ms=' + r.durationMs);
}
Integer before = Limits.getCallouts();
AIToolTypes.Request request = new AIToolTypes.Request('github_get_repository', none);
Assert.areEqual('NOT_AUTHORIZED', AIToolExecutor.execute(new AIToolTypes.Context(deniedId, projectId), request).errorCode);
Assert.areEqual('MISSING_PROJECT', AIToolExecutor.execute(new AIToolTypes.Context(readerId, null), request).errorCode);
Assert.areEqual('INVALID_ARGUMENTS', AIToolExecutor.execute(ctx,
  new AIToolTypes.Request('github_read_file', new Map<String, Object>{'path'=>'../outside'})).errorCode);
Assert.areEqual(before, Limits.getCallouts());
System.debug('All three denied requests made zero callouts.');
