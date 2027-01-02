public with sharing class AICiGate {
  public class Report {
    public List<Long> earlierRuns = new List<Long>();
    public String failurePolicy, classification;
    public Integer correctionAttempt, maxCorrections;
    public String schemaVersion = '1',
      phase,
      mode,
      owner,
      repo,
      repositoryId,
      workflowName,
      workflowPath,
      event,
      branch,
      target,
      parent,
      published,
      tested,
      mergeSha,
      correlation,
      externalStatus,
      conclusion,
      url,
      problem,
      kind;
    public Id stepId, runId, approval, publicationStep, artifactVersion;
    public Long workflowId, externalId, runNumber, durationSeconds;
    public Integer attempt, prNumber, polls = 0, retries = 0;
    public Datetime since, deadline, checked, nextPoll, started, finished;
    public Boolean inspection;
    public AIWorkspaceValidation.Plan plan;
    public AIQualityGate.Assessment qa;
    public String sourceNode, sourceHash;
    public Id sourceStep;
    public AIWorkspaceInspection.Result execution;
    public Boolean truncated = false;
    public List<AICiApi.Job> jobs = new List<AICiApi.Job>();
    public List<AICiApi.Asset> artifacts = new List<AICiApi.Asset>();
    public List<String> failures = new List<String>();
    // Short, filtered problems published by the failed job.
    public List<AICiApi.Finding> errors;
  }
  // Most checks finish within a minute, so the first polls follow each other
  // directly. Later polls wait for the configured interval.
  private static final Integer QUICK_POLLS = 15, SLOW_POLLS = 32;
  private static AIExecutionContext dispatchContext;
  public static Boolean authorized(AIExecutionContext c) {
    return dispatchContext != null && dispatchContext === c;
  }
  private static void check(Boolean ok, String message) {
    AIChangeSet.check(ok, message);
  }
  public static String clean(String value) {
    if (String.isBlank(value))
      return 'Unnamed';
    if (
      value.length() > 300 ||
      AIRepositoryPolicy.sensitive(value) ||
      Pattern.compile(
          '(?i)(https?://|password|token|secret|bearer|authorization|[a-z0-9_+/=-]{28,})'
        )
        .matcher(value)
        .find()
    )
      return 'Withheld';
    return value.replaceAll('[^a-zA-Z0-9_ ()./-]', ' ').left(100);
  }
  // Test output is untrusted. Keep a few short messages and drop anything private.
  public static List<AICiApi.Finding> errors(List<AICiApi.Finding> found) {
    List<AICiApi.Finding> result = new List<AICiApi.Finding>();
    Set<String> seen = new Set<String>();
    for (AICiApi.Finding raw : found) {
      if (
        raw.annotation_level != 'failure' ||
        String.isBlank(raw.message) ||
        raw.message.startsWith('Process completed with exit code')
      )
        continue;
      AICiApi.Finding item = new AICiApi.Finding();
      item.path = raw.path?.contains('force-app/') == true
        ? 'force-app/' +
          raw.path.substringAfter('force-app/')
            .replaceAll('[^a-zA-Z0-9_ ./-]', '')
            .left(200)
        : null;
      item.start_line = raw.start_line;
      item.title = AIRepositoryPolicy.sensitive(raw.title)
        ? 'Withheld'
        : raw.title?.left(200);
      item.message = AIRepositoryPolicy.sensitive(raw.message)
        ? 'Withheld'
        : raw.message.replaceAll('\\u001B\\[[0-9;]*[A-Za-z]', '')
            .replaceAll('https?://\\S+', '[link]')
            .replaceAll('[A-Za-z0-9+=_]{40,}', '[value]')
            .left(600);
      if (seen.add(item.path + item.message))
        result.add(item);
      if (result.size() == 5)
        break;
    }
    return result;
  }
  private static String github(Report r) {
    return 'https://github.com/' +
      r.owner +
      '/' +
      r.repo +
      '/actions/runs/' +
      r.externalId;
  }
  public static void policy(AIExecutionContext c) {
    AICiConfig.Policy approved = c.testPolicy();
    if (approved == null)
      return;
    check(
      AICiConfig.unchanged(c.requirement.Project__c, approved),
      'CI_POLICY_CHANGED'
    );
  }
  private static Report initialize(
    AIExecutionContext c,
    AIGitPublication.State s
  ) {
    AICiConfig.Policy cfg = c.testPolicy();
    Report r = new Report();
    r.runId = c.runId;
    r.stepId = c.claim.Id;
    r.inspection = s == null;
    r.approval = s?.approval;
    r.publicationStep = s?.publicationStep;
    r.artifactVersion = s?.version;
    r.owner = s == null ? c.repository.owner : s.snap.owner;
    r.repo = s == null ? c.repository.repo : s.snap.repo;
    r.repositoryId = cfg.repositoryId;
    r.workflowName = cfg.name;
    r.workflowId = cfg.workflowId;
    r.workflowPath = cfg.path;
    if (s == null) {
      r.branch = c.repository.branch;
    } else {
      r.branch = s.branch;
      r.published = s.revision;
      r.target = (s.targetSnapshot ?? s.snap).branch;
      r.parent = (s.targetSnapshot ?? s.snap).commitSha;
    }
    r.mode = cfg.mode;
    r.phase = 'VALIDATING';
    Map<String, Object> options = c.workflow.getNode(c.currentNode).config;
    if (s == null && options.containsKey('changeSetSourceNodeId')) {
      r.sourceNode = (String) options.get('changeSetSourceNodeId');
      AIExecutionContext.NodeOutput source = c.outputs.get(r.sourceNode);
      check(
        source?.outcome == 'success' &&
          source.versionId != null &&
          source.stepId != null &&
          source.proposalHash != null &&
          c.repository.commitSha != null,
        'CI_INVALID_SOURCE'
      );
      r.sourceStep = source.stepId;
      r.artifactVersion = source.versionId;
      r.sourceHash = source.proposalHash;
      r.published = AIChangeSet.sha(c.repository.commitSha);
    }
    r.failurePolicy = (String) options.get('failurePolicy') ??
      'STOP_AND_REPORT';
    if (c.fix != null)
      for (AIRemediation.Cycle previous : c.fix.history)
        r.earlierRuns.add(previous.externalRun);
    r.correctionAttempt = c.fix?.history.size() ?? 0;
    r.maxCorrections = r.failurePolicy == 'START_REMEDIATION'
      ? ((Integer) options.get('maxCorrections') ?? 3)
      : 0;
    String pull = (String) options.get('pullNodeId');
    if (s != null)
      r.since = Datetime.valueOfGmt(s.stamp.replace('T', ' ').replace('Z', ''));
    if (pull != null) {
      AIGitPull.Result pr = (AIGitPull.Result) JSON.deserialize(
        c.getOutput(pull),
        AIGitPull.Result.class
      );
      check(
        pr.run == s.run &&
          pr.publicationStep == s.publicationStep &&
          pr.revision == s.revision &&
          pr.approval == s.approval &&
          pr.prNumber > 0 &&
          pr.created != null,
        'CI_PR_SOURCE'
      );
      r.prNumber = pr.prNumber;
      if (c.fix == null)
        r.since = pr.created;
    }
    r.event = cfg.mode == 'DISPATCH_WORKFLOW'
      ? 'workflow_dispatch'
      : pull == null ? 'push' : 'pull_request';
    r.deadline = AIWorkflowDispatcher.clockNow()
      .addMinutes(
        (Integer) options.get('minutes') ??
          AIPrecheck.minutes(c.workflow.getNode(c.currentNode), cfg)
      );
    r.correlation =
      'agentops-' + EncodingUtil.convertToHex(Crypto.generateAesKey(128));
    if (c.qa != null && c.currentNode == c.qa.gate)
      AIQualityGate.initialize(c, r);
    return r;
  }
  @TestVisible
  private static void livePull(Report r) {
    if (r.prNumber == null)
      return;
    AIGitHubClient.Response response = new AIGitHubClient.Response();
    AIGitPull.Pull p = (AIGitPull.Pull) AIGitHubClient.get(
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
    check(response.error == null, response.error?.code);
    check(
      p.prNumber == r.prNumber &&
        p.state == 'open' &&
        String.valueOf(p.head?.repo?.id) == r.repositoryId &&
        String.valueOf(p.base?.repo?.id) == r.repositoryId &&
        r.branch.equals(p.head.ref) &&
        r.target.equals(p.base.ref) &&
        r.published == p.head.sha &&
        r.parent == p.base.sha,
      'CI_PR_CHANGED'
    );
    if (r.event == 'pull_request') {
      // GitHub recomputes the test merge asynchronously after a push. The head
      // and base above are pinned, so only a result for the merge commit itself
      // depends on it.
      check(
        r.tested == null ||
          r.tested == r.published ||
          r.tested == p.merge_commit_sha,
        'CI_MERGE_CHANGED'
      );
      r.mergeSha = p.merge_commit_sha;
    }
  }
  @TestVisible
  private static Boolean matches(
    Report r,
    AICiApi.RunData data,
    Boolean correlate
  ) {
    if (
      data?.id == null ||
      (r.earlierRuns != null && r.earlierRuns.contains(data.id)) ||
      data.workflow_id != r.workflowId ||
      String.valueOf(data.repository?.id) != r.repositoryId ||
      String.valueOf(data.head_repository?.id) != r.repositoryId ||
      data.event != r.event ||
      !r.branch.equals(data.head_branch) ||
      data.created_at == null ||
      data.created_at < r.since ||
      data.created_at > r.deadline ||
      data.run_attempt == null ||
      data.run_attempt < 1
    )
      return false;
    if (r.event == 'pull_request') {
      if (data.pull_requests == null || data.pull_requests.size() != 1)
        return false;
      AIGitPull.Pull link = data.pull_requests[0];
      if (
        link.prNumber != r.prNumber ||
        link.head?.sha != r.published ||
        link.base?.sha != r.parent ||
        !r.branch.equals(link.head?.ref) ||
        !r.target.equals(link.base?.ref) ||
        String.valueOf(link.head.repo?.id) != r.repositoryId ||
        String.valueOf(link.base.repo?.id) != r.repositoryId
      )
        return false;
      return data.head_sha == r.published ||
        (r.mergeSha != null &&
        data.head_sha == r.mergeSha);
    }
    return data.head_sha == r.published &&
      (r.inspection == true
        ? data.run_attempt == 1 && r.correlation.equals(data.display_title)
        : !correlate || data.display_title?.contains(r.correlation) == true);
  }
  @TestVisible
  private static Long discover(
    Report r,
    AICiApi.Runs batch,
    Boolean correlate
  ) {
    check(
      batch?.workflow_runs != null &&
        batch.total_count == batch.workflow_runs.size() &&
        batch.total_count <= 10,
      'CI_DISCOVERY_OVERFLOW'
    );
    Long found;
    for (AICiApi.RunData item : batch.workflow_runs)
      if (matches(r, item, correlate)) {
        check(found == null, 'CI_AMBIGUOUS_RUN');
        found = item.id;
      }
    return found;
  }
  private static AINodeResult pause(Report r, Integer minutes) {
    AINodeResult result = new AINodeResult('success');
    result.checkpoint = true;
    if (minutes > 0 && r.deadline != null)
      minutes = Math.min(
        minutes,
        Math.max(
          1,
          Integer.valueOf(
            (r.deadline.getTime() -
            AIWorkflowDispatcher.clockNow().getTime() +
            59999) / 60000
          )
        )
      );
    result.delayMinutes = minutes;
    r.nextPoll = AIWorkflowDispatcher.clockNow().addMinutes(minutes);
    return result;
  }
  private static AINodeResult wait(Report r, AICiConfig.Policy cfg) {
    return pause(r, r.polls < QUICK_POLLS ? 0 : cfg.intervalMinutes);
  }
  private static AINodeResult finish(Report r, String problem, String kind) {
    if (problem == 'CI_TIMEOUT')
      r.classification = 'MONITORING_TIMEOUT';
    r.kind = kind;
    r.problem = problem;
    r.nextPoll = null;
    r.phase = problem == null
      ? 'COMPLETED'
      : problem == 'CI_TIMEOUT' ? 'TIMED_OUT' : 'FAILED';
    AINodeResult result = problem == null
      ? new AINodeResult('success')
      : AINodeResult.failure(problem, true);
    if (problem != null)
      result.metadata.put('errorCode', problem);
    result.output.text = JSON.serialize(r);
    result.output.proposalHash = AIChangeSet.hash(result.output.text);
    return result;
  }
  public static AINodeResult failure(AIExecutionContext c, String code) {
    Report r = c.ci;
    if (r == null) {
      r = new Report();
      r.runId = c.runId;
      r.stepId = c.claim?.Id;
      c.ci = r;
    }
    if (
      new Set<String>{
          'TIMEOUT',
          'CALLOUT_FAILED',
          'SERVER_ERROR',
          'RATE_LIMITED',
          'NOT_FOUND_OR_HIDDEN'
        }
        .contains(code) &&
      r.deadline != null &&
      r.retries < Math.min(3, c.maxRetries)
    ) {
      r.retries++;
      r.problem = code;
      Integer delay = Math.max(
        r.retries,
        ((AICiApi.retrySeconds ?? 0) + 59) / 60
      );
      if (
        delay <= 10 &&
        AIWorkflowDispatcher.clockNow().addMinutes(delay) < r.deadline
      )
        return pause(r, delay);
    }
    r.classification = code == 'FORBIDDEN' ||
      code == 'UNAUTHORIZED'
      ? 'AUTHORIZATION'
      : code == 'CI_AMBIGUOUS_RUN'
          ? 'AMBIGUOUS_EXECUTION'
          : 'MONITORING_OR_INFRASTRUCTURE';
    return finish(r, code, 'Monitoring failure');
  }
  @TestVisible
  private static Boolean passed(AICiApi.RunData data) {
    return 'completed'.equals(data.status) && 'success'.equals(data.conclusion);
  }
  private static void observe(
    Report r,
    AICiApi.RunData data,
    Boolean correlate
  ) {
    check(
      data?.id == r.externalId && matches(r, data, correlate),
      'CI_RUN_MISMATCH'
    );
    check(
      r.attempt == null || r.attempt == data.run_attempt,
      'CI_ATTEMPT_CHANGED'
    );
    r.attempt = data.run_attempt;
    r.runNumber = data.run_number;
    r.tested = data.head_sha;
    r.externalStatus = clean(data.status);
    r.conclusion = data.conclusion == null ? null : clean(data.conclusion);
    r.started = data.run_started_at;
    r.checked = AIWorkflowDispatcher.clockNow();
    r.url = github(r) + '/attempts/' + r.attempt;
    if (data.status == 'completed') {
      r.finished = data.updated_at;
      if (r.started != null && r.finished != null && r.finished >= r.started)
        r.durationSeconds = (r.finished.getTime() - r.started.getTime()) / 1000;
    }
  }
  private static AIWorkspaceInspection.Result collect(
    AIExecutionContext c,
    Report r,
    AICiApi api
  ) {
    AICiApi.Jobs details = api.jobs(r.externalId, r.attempt);
    AICiApi.Assets assets = api.artifacts(r.externalId);
    AIWorkspaceInspection.Result execution;
    if (r.inspection == true)
      execution = AIWorkspaceInspection.retrieve(c, r, assets);
    r.jobs.clear();
    r.artifacts.clear();
    r.failures.clear();
    r.truncated =
      details.total_count > details.jobs.size() ||
      assets.total_count > assets.artifacts.size();
    for (AICiApi.Job job : details.jobs) {
      check(
        job.id > 0 &&
          job.run_id == r.externalId &&
          (job.run_attempt == null ||
          job.run_attempt == r.attempt),
        'CI_JOB_MISMATCH'
      );
      job.name = clean(job.name);
      job.url = github(r) + '/job/' + job.id;
      job.status = clean(job.status);
      job.conclusion = job.conclusion == null ? null : clean(job.conclusion);
      if (job.conclusion == 'failure')
        r.failures.add(job.name);
      List<AICiApi.JobStep> steps = new List<AICiApi.JobStep>();
      if (job.steps != null)
        for (AICiApi.JobStep item : job.steps) {
          item.name = clean(item.name);
          item.status = clean(item.status);
          item.conclusion = item.conclusion == null
            ? null
            : clean(item.conclusion);
          if (item.conclusion == 'failure' && r.failures.size() < 40)
            r.failures.add(job.name + ' / ' + item.name);
          if (steps.size() < 15)
            steps.add(item);
          else
            r.truncated = true;
        }
      job.steps = steps;
      r.jobs.add(job);
    }
    for (AICiApi.Asset asset : assets.artifacts) {
      asset.name = clean(asset.name);
      r.artifacts.add(asset);
    }
    return execution;
  }
  public static AINodeResult execute(
    AIExecutionContext c,
    AIGitPublication.State s
  ) {
    AIGitAction.current(c);
    policy(c);
    AICiConfig.Policy cfg = c.testPolicy();
    check(
      cfg != null &&
      (s == null
        ? c.workflow.getNode(c.currentNode).config.get('inspect') == true &&
          AIWorkspaceInspection.PATH.equals(cfg.path) &&
          cfg.correlation == true &&
          cfg.mode == 'DISPATCH_WORKFLOW'
        : cfg.repositoryId == s.repositoryId && s.phase == 'Verified'),
      'CI_POLICY_CHANGED'
    );
    if (c.ci == null)
      c.ci = initialize(c, s);
    if (c.qa != null && c.currentNode == c.qa.gate && c.qa.problem != null)
      return finish(c.ci, c.qa.problem, 'QA blocked');
    Report r = c.ci;
    check(
      c.claim.Id == r.stepId &&
        r.runId == c.runId &&
        (s == null
          ? r.inspection == true
          : s.revision == r.published && r.runId == s.run),
      'CI_STALE_CHECKPOINT'
    );
    if (
      r.deadline <= AIWorkflowDispatcher.clockNow() ||
      r.polls >= QUICK_POLLS + SLOW_POLLS
    )
      return finish(r, 'CI_TIMEOUT', 'Monitoring failure');
    if (r.nextPoll != null && r.nextPoll > AIWorkflowDispatcher.clockNow())
      return pause(
        r,
        Math.max(
          1,
          Integer.valueOf(
            (r.nextPoll.getTime() -
            AIWorkflowDispatcher.clockNow().getTime() +
            59999) / 60000
          )
        )
      );
    if (s == null)
      AIWorkspaceInspection.verify(c, r);
    else
      AIGitPublication.verifyCI(r);
    AICiApi api = new AICiApi(r.owner, r.repo);
    AICiApi.Workflow w = api.workflow(r.workflowId);
    check(
      w.id == r.workflowId && w.state == 'active' && cfg.path.equals(w.path),
      'CI_WORKFLOW_CHANGED'
    );
    livePull(r);
    if (r.phase == 'VALIDATING') {
      check(
        cfg.blobSha == AICiConfig.fingerprint(cfg, r.published),
        'CI_WORKFLOW_CHANGED'
      );
      if (r.event == 'workflow_dispatch') {
        AIFeedback.charge(c, true);
        r.since = AIWorkflowDispatcher.clockNow().addSeconds(-1);
        r.phase = 'DISPATCHING';
        return pause(r, 0);
      }
      r.phase = 'DISCOVERING_RUN';
    }
    if (r.phase == 'DISPATCHING') {
      check(
        cfg.blobSha == AICiConfig.fingerprint(cfg, null),
        'CI_WORKFLOW_CHANGED'
      );
      if (s == null) {
        AIWorkspaceInspection.verify(c, r);
        AIGitAction.current(c);
      } else {
        AIGitPublication.verifyCI(r);
        livePull(r);
        AIGitPublication.beforePull(c, s);
      }
      r.since = AIWorkflowDispatcher.clockNow().addSeconds(-1);
      r.phase = 'WAITING_FOR_RUN';
      dispatchContext = c;
      try {
        AICiApi.Dispatched receipt = api.dispatch(c);
        r.externalId = receipt.workflow_run_id;
        if (r.externalId != null)
          c.externalReceipt = 'GitHub Actions run ' + github(r);
      } catch (AIChangeSet.InvalidException e) {
        if (
          !new Set<String>{
              'TIMEOUT',
              'SERVER_ERROR',
              'CALLOUT_FAILED',
              'INVALID_RESPONSE',
              'RESPONSE_TOO_LARGE'
            }
            .contains(e.getMessage())
        )
          throw e;
        r.problem = 'CI_DISPATCH_UNCONFIRMED';
      } finally {
        dispatchContext = null;
      }
      return wait(r, cfg);
    }
    r.polls++;
    r.checked = AIWorkflowDispatcher.clockNow();
    if (r.externalId == null)
      r.externalId = discover(r, api.runs(r), cfg.correlation == true);
    if (r.externalId == null) {
      r.phase = 'DISCOVERING_RUN';
      return wait(r, cfg);
    }
    AICiApi.RunData data = api.getRun(r.externalId);
    // GitHub shows a new run shortly before it applies the run name.
    if (
      r.attempt == null &&
      r.polls < 5 &&
      !matches(r, data, cfg.correlation == true)
    )
      return wait(r, cfg);
    observe(r, data, cfg.correlation == true);
    r.problem = null;
    if (data.status != 'completed') {
      check(
        new Set<String>{
            'queued',
            'in_progress',
            'requested',
            'waiting',
            'pending'
          }
          .contains(data.status),
        'CI_UNKNOWN_STATUS'
      );
      r.phase = 'MONITORING';
      return wait(r, cfg);
    }
    r.phase = 'COLLECTING_RESULTS';
    AIWorkspaceInspection.Result execution = collect(c, r, api);
    AICiApi.RunData finalRun = api.getRun(r.externalId);
    check(
      finalRun.status == 'completed' &&
        finalRun.conclusion == data.conclusion &&
        finalRun.run_attempt == r.attempt &&
        matches(r, finalRun, cfg.correlation == true),
      'CI_ATTEMPT_CHANGED'
    );
    if (s == null)
      AIWorkspaceInspection.verify(c, r);
    else
      AIGitPublication.verifyCI(r);
    livePull(r);
    if (r.deadline <= AIWorkflowDispatcher.clockNow())
      return finish(r, 'CI_TIMEOUT', 'Monitoring failure');
    r.execution = execution;
    if (r.plan != null) {
      AINodeResult validated = finish(
        r,
        passed(data) ? null : execution.errorCode,
        passed(data) ? 'Validation passed' : 'Validation did not pass'
      );
      execution.diff = null;
      validated.metadata.put(
        'implementationVersionId',
        String.valueOf(r.plan.versionId)
      );
      validated.metadata.put(
        'applicationReportId',
        String.valueOf(r.plan.applicationReport)
      );
      return validated;
    }
    if (passed(data)) {
      AINodeResult success = finish(r, null, 'Workflow succeeded');
      if (execution?.diff != null) {
        success.implementationPatch = execution.diff;
        String policy = (String) c.workflow.getNode(c.currentNode)
          .config.get('validation');
        if (policy != null) {
          // Commit the verified File and a fresh correlation before the second dispatch.
          Report next = initialize(c, null);
          next.deadline = r.deadline;
          next.earlierRuns.add(r.externalId);
          next.plan = new AIWorkspaceValidation.Plan();
          next.plan.operations = AIWorkspaceValidation.selected(
            policy,
            c.metadata
          );
          next.plan.stepId = r.stepId;
          next.plan.repositoryId = r.repositoryId;
          next.plan.implementationHash = execution.implementationHash;
          next.plan.treeSha = execution.treeSha;
          next.plan.baseCommit = r.published;
          if (c.debugging != null)
            c.debugging.latest().applicationCorrelation = r.correlation;
          c.ci = next;
          success.checkpoint = true;
          success.delayMinutes = 0;
          return success;
        }
        // The File-backed step output holds the diff. Keep checkpoints small.
        execution.diff = null;
      }
      return success;
    }
    if (s == null)
      return finish(r, 'CI_GATE_FAILED', 'Inspection failed');
    if (AIRemediation.enabled(c.workflow.getNode(c.currentNode)))
      try {
        List<AICiApi.Finding> found = new List<AICiApi.Finding>();
        for (AICiApi.Job job : r.jobs)
          if (job.conclusion == 'failure' && found.isEmpty())
            found = api.findings(job.id);
        r.errors = errors(found);
      } catch (AIChangeSet.InvalidException e) {
        // The step names still identify the failure.
        r.errors = null;
      }
    r.classification = AIRemediation.decision(c, r);
    AINodeResult result = finish(r, 'CI_GATE_FAILED', 'Workflow did not pass');
    if (r.classification == 'TEST' || r.classification == 'BUILD') {
      result.fatal = false;
      result.nextNode = (String) c.workflow.getNode(c.currentNode)
        .config.get('analysisNodeId');
    } else if (
      c.workflow.getNode(c.currentNode).config.get('analyzeFailure') == true
    ) {
      result.fatal = false;
      result.nextNode = AITransitionService.resolve(
        c,
        c.workflow.getNode(c.currentNode),
        result
      );
    }
    return result;
  }
  public static String view(Id runId, Id stepId, Boolean refresh) {
    AI_Run__c row = AIRunService.state(runId);
    AIExecutionContext c = AIExecutionContext.load(row);
    AI_Step_Run__c claim = [
      SELECT Status__c, Node_Key__c, Output__c
      FROM AI_Step_Run__c
      WHERE
        Id = :stepId
        AND Run__c = :runId
        AND Node_Type__c = 'runAutomatedTests'
      WITH USER_MODE
    ];
    Report r = c.ci;
    if (c.qa != null) {
      for (String key : new List<String>{ c.qa.gate, c.qa.developerGate })
        if (c.outputs.get(key)?.stepId == stepId)
          return c.getOutput(key);
    }
    if (c.debugging != null)
      for (AIDebugCycle.Attempt a : c.debugging.history)
        if (a.gateStep == stepId && a.reportId != null)
          return AIDebugCycle.read(a.reportId, a.reportHash);
    if (c.fix != null)
      for (AIRemediation.Cycle h : c.fix.history)
        if (h.failedStep == stepId) {
          String raw = AIRemediation.file(h.failedVersion);
          check(AIChangeSet.hash(raw) == h.failureHash, 'REPORT_CHANGED');
          return raw;
        }
    if (
      (c.feedback != null || (c.precheck != null && r?.stepId != stepId)) &&
      claim.Output__c != null
    ) {
      // Superseded gates keep their exact report on the immutable step row.
      Map<String, Object> saved = (Map<String, Object>) ((Map<String, Object>) JSON.deserializeUntyped(
          AIExecutionContext.restore(claim.Output__c)
        ))
        .get('result');
      if (saved?.get('versionId') != null && saved.get('proposalHash') != null)
        return AIDebugCycle.read(
          (Id) saved.get('versionId'),
          (String) saved.get('proposalHash')
        );
    }
    if (r == null || r.stepId != stepId)
      return row.Status__c == 'Cancelled'
        ? '{"phase":"CANCELLED","problem":"External execution may continue"}'
        : null;
    if (row.Status__c == 'Cancelled' && claim.Status__c != 'Completed') {
      r.phase = 'CANCELLED';
      r.problem = 'External execution may continue';
      return JSON.serialize(r);
    }
    if (refresh == true && r.approval != null) {
      try {
        policy(c);
        AIGitPublication.verifyCI(r);
        livePull(r);
        AICiApi api = new AICiApi(r.owner, r.repo);
        if (
          r.externalId == null &&
          r.phase != 'DISPATCHING' &&
          r.phase != 'VALIDATING'
        )
          r.externalId = discover(
            r,
            api.runs(r),
            c.ciPolicy.correlation == true
          );
        if (r.externalId != null)
          observe(r, api.getRun(r.externalId), c.ciPolicy.correlation == true);
      } catch (AIChangeSet.InvalidException e) {
        r.problem = e.getMessage();
        r.phase = 'STALE_OR_UNVERIFIED';
      }
    }
    return JSON.serialize(r);
  }
}
