public with sharing class AICiApi {
  public class Workflow {
    public Long id;
    public String name, path, state;
  }
  public class Catalog {
    public Integer total_count;
    public List<Workflow> workflows;
  }
  public class Dispatch {
    public String ref;
    public Boolean return_run_details = true;
    public Map<String, String> inputs = new Map<String, String>();
  }
  public class Dispatched {
    public Long workflow_run_id;
  }
  public class RunData {
    public Long id, workflow_id, run_number;
    public Integer run_attempt;
    public String head_branch,
      head_sha,
      event,
      status,
      conclusion,
      display_title;
    public Datetime created_at, run_started_at, updated_at;
    public AIGitHubService.Repository repository, head_repository;
    public List<AIGitPull.Pull> pull_requests;
  }
  public class Runs {
    public Integer total_count;
    public List<RunData> workflow_runs;
  }
  public class JobStep {
    public String name, status, conclusion;
  }
  public class Job {
    public Long id, run_id;
    public Integer run_attempt;
    public String name, status, conclusion, url;
    public List<JobStep> steps;
  }
  public class Jobs {
    public Integer total_count;
    public List<Job> jobs;
  }
  public class Asset {
    public Long id, size_in_bytes;
    public String name;
    public Boolean expired;
  }
  public class Assets {
    public Integer total_count;
    public List<Asset> artifacts;
  }
  // A problem that a workflow published for one file, such as a failed assertion.
  public class Finding {
    public String path, annotation_level, title, message;
    public Integer start_line;
  }
  private List<String> root;
  public AICiApi(String owner, String repo) {
    AIChangeSet.check(
      AIGitHubService.validRepository(owner, repo),
      'INVALID_REPOSITORY'
    );
    root = new List<String>{ 'repos', owner, repo, 'actions' };
  }
  private static Boolean sending = false;
  public static Boolean dispatching() {
    return sending;
  }
  public static Integer retrySeconds { get; private set; }
  private Object request(
    String suffix,
    Map<String, String> params,
    Type model,
    Dispatch payload
  ) {
    List<String> parts = root.clone();
    if (suffix.startsWith('check-runs/'))
      parts.remove(3);
    parts.addAll(suffix.split('/'));
    AIGitHubClient.Response response = new AIGitHubClient.Response();
    Object result;
    if (payload == null)
      result = AIGitHubClient.get(parts, params, model, response);
    else {
      sending = true;
      try {
        result = AIGitHubClient.dispatchCI(parts, payload, response);
      } finally {
        sending = false;
      }
    }
    if (response.error != null) {
      retrySeconds = response.quota.retryAfter;
      if (response.quota.remaining == 0 && response.quota.reset != null)
        retrySeconds = Math.max(
          retrySeconds ?? 0,
          Integer.valueOf(
            response.quota.reset - System.now().getTime() / 1000
          ) + 1
        );
      throw new AIChangeSet.InvalidException(
        response.statusCode == 422
          ? 'CI_CHECK_DISPATCH_INPUTS'
          : response.error.code
      );
    }
    return result;
  }
  public List<Workflow> workflows() {
    List<Workflow> allRows = new List<Workflow>();
    for (Integer p = 1; p <= 3; p++) {
      Catalog batch = (Catalog) request(
        'workflows',
        new Map<String, String>{
          'per_page' => '50',
          'page' => String.valueOf(p)
        },
        Catalog.class,
        null
      );
      allRows.addAll(batch.workflows);
      if (allRows.size() >= batch.total_count)
        return allRows;
    }
    throw new AIChangeSet.InvalidException('CI_WORKFLOW_LIST_LIMIT');
  }
  public Workflow workflow(Long key) {
    return (Workflow) request('workflows/' + key, null, Workflow.class, null);
  }
  public Runs runs(AICiGate.Report r) {
    Map<String, String> query = new Map<String, String>{
      'branch' => r.branch,
      'event' => r.event,
      'per_page' => '10',
      'created' => '>=' + r.since.formatGMT('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'')
    };
    if (r.event != 'pull_request')
      query.put('head_sha', r.published);
    return (Runs) request(
      'workflows/' + r.workflowId + '/runs',
      query,
      Runs.class,
      null
    );
  }
  public RunData getRun(Long key) {
    return (RunData) request('runs/' + key, null, RunData.class, null);
  }
  public Jobs jobs(Long key, Integer attempt) {
    return (Jobs) request(
      'runs/' + key + '/attempts/' + attempt + '/jobs',
      new Map<String, String>{ 'per_page' => '20' },
      Jobs.class,
      null
    );
  }
  // GitHub uses the job ID as the check run ID.
  public List<Finding> findings(Long job) {
    return (List<Finding>) request(
      'check-runs/' + job + '/annotations',
      new Map<String, String>{ 'per_page' => '30' },
      List<Finding>.class,
      null
    );
  }
  // Runs that a merge started. The file name identifies the workflow.
  public Runs pushed(String file, String sha) {
    return (Runs) request(
      'workflows/' + file + '/runs',
      new Map<String, String>{
        'event' => 'push',
        'head_sha' => sha,
        'per_page' => '5'
      },
      Runs.class,
      null
    );
  }
  public Assets artifacts(Long key) {
    return (Assets) request(
      'runs/' + key + '/artifacts',
      new Map<String, String>{ 'per_page' => '20' },
      Assets.class,
      null
    );
  }
  public Dispatched dispatch(AIExecutionContext c) {
    AIChangeSet.check(AICiGate.authorized(c), 'CI_DISPATCH_DENIED');
    Dispatch payload = new Dispatch();
    payload.ref = c.ci.branch;
    if (c.testPolicy().correlation == true)
      payload.inputs.put('agentops_execution', c.ci.correlation);
    if (c.ci.inspection == true) {
      payload.inputs.put('agentops_run', String.valueOf(c.runId));
      payload.inputs.put('target_sha', c.ci.published);
      if (c.ci.plan != null)
        AIWorkspaceValidation.attach(c, payload);
      else if (c.ci.sourceNode != null)
        AIWorkspaceInspection.attach(c, c.ci, payload);
    }
    return (Dispatched) request(
      'workflows/' + c.ci.workflowId + '/dispatches',
      null,
      Dispatched.class,
      payload
    );
  }
}
