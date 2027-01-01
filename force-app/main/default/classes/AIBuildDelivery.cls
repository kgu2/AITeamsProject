// Reads what happened to a pull request after the build. It never merges or deploys.
public with sharing class AIBuildDelivery {
  private static final Integer START_MINUTES = 3;

  public static Map<String, Object> check(Id runId) {
    AI_Run__c run = [
      SELECT
        Requirement__r.Project__r.Deployment_Workflow__c,
        Requirement__r.Project__r.GitHub_Owner__c,
        Requirement__r.Project__r.GitHub_Repository__c
      FROM AI_Run__c
      WHERE Id = :runId
      WITH USER_MODE
    ];
    List<AI_Step_Run__c> steps = [
      SELECT Output__c
      FROM AI_Step_Run__c
      WHERE
        Run__c = :runId
        AND Node_Type__c = 'createPullRequest'
        AND Status__c = 'Completed'
      WITH USER_MODE
      ORDER BY Sequence__c DESC
      LIMIT 1
    ];
    if (steps.isEmpty())
      return null;
    Map<String, Object> saved = (Map<String, Object>) ((Map<String, Object>) JSON.deserializeUntyped(
        steps[0].Output__c
      ))
      .get('metadata');
    AIGitPull.Result r = (AIGitPull.Result) JSON.deserialize(
      (String) saved.get('pull'),
      AIGitPull.Result.class
    );
    AIGitHubClient.Response response = new AIGitHubClient.Response();
    AIGitPull.Pull pull = (AIGitPull.Pull) AIGitHubClient.get(
      new List<String>{
        'repos',
        r.owner,
        r.repo,
        'pulls',
        String.valueOf(r.prNumber)
      },
      null,
      AIGitPull.Pull.class,
      response
    );
    AIChangeSet.check(
      response.error == null &&
        pull.prNumber == r.prNumber &&
        String.valueOf(pull.base?.repo?.id) == r.repositoryId &&
        r.branch.equals(pull.head?.ref),
      'PULL_REQUEST_UNAVAILABLE'
    );
    AI_Project__c p = run.Requirement__r.Project__r;
    Boolean deploys =
      String.isNotBlank(p.Deployment_Workflow__c) &&
      r.owner.equalsIgnoreCase(p.GitHub_Owner__c) &&
      r.repo.equalsIgnoreCase(p.GitHub_Repository__c);
    if (pull.merged != true) {
      Map<String, Object> view = result(
        pull.state == 'closed'
          ? 'closed'
          : pull.draft == true ? 'draft' : 'open'
      );
      view.put('deploys', deploys);
      return view;
    }
    if (!deploys)
      return result('merged');
    AIChangeSet.check(
      Pattern.matches('[A-Za-z0-9_.-]{1,80}\\.ya?ml', p.Deployment_Workflow__c),
      'INVALID_DEPLOYMENT_WORKFLOW'
    );
    return deployment(r, pull, new AICiApi(r.owner, r.repo), p);
  }

  private static Map<String, Object> deployment(
    AIGitPull.Result r,
    AIGitPull.Pull pull,
    AICiApi api,
    AI_Project__c p
  ) {
    AICiApi.RunData found;
    for (
      AICiApi.RunData item : api.pushed(
          p.Deployment_Workflow__c,
          AIChangeSet.sha(pull.merge_commit_sha)
        )
        .workflow_runs
    )
      if (
        item.head_sha == pull.merge_commit_sha &&
        item.event == 'push' &&
        (found == null ||
        item.id > found.id)
      )
        found = item;
    if (found == null)
      return result(
        pull.merged_at.addMinutes(START_MINUTES) > System.now()
          ? 'waiting'
          : 'none'
      );
    if (found.status != 'completed')
      return result('deploying', r, found);

    Boolean skipped = false;
    List<AICiApi.Finding> findings = new List<AICiApi.Finding>();
    for (AICiApi.Job job : api.jobs(found.id, found.run_attempt).jobs) {
      if (job.conclusion == 'skipped')
        skipped = true;
      else
        findings.addAll(api.findings(job.id));
    }
    // A step that did not run is never reported as deployed.
    Map<String, Object> view = result(
      found.conclusion != 'success'
        ? 'failed'
        : skipped ? 'nothing' : 'deployed',
      r,
      found
    );
    List<String> problems = new List<String>(), notes = new List<String>();
    for (AICiApi.Finding f : AICiGate.errors(findings))
      problems.add(f.message);
    for (AICiApi.Finding f : findings)
      if (
        f.annotation_level == 'warning' &&
        f.title == 'Not deployed' &&
        !AIRepositoryPolicy.sensitive(f.message) &&
        notes.size() < 10
      )
        notes.add(f.message.left(300));
    view.put('problems', problems);
    view.put('notes', notes);
    return view;
  }
  private static Map<String, Object> result(String state) {
    return new Map<String, Object>{ 'state' => state };
  }
  private static Map<String, Object> result(
    String state,
    AIGitPull.Result r,
    AICiApi.RunData found
  ) {
    return new Map<String, Object>{
      'state' => state,
      'url' => 'https://github.com/' +
      r.owner +
      '/' +
      r.repo +
      '/actions/runs/' +
      found.id
    };
  }
}
