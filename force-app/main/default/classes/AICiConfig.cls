public with sharing class AICiConfig {
  public class Policy {
    public String mode, name, path, blobSha, repositoryId, owner, repo;
    public Long workflowId;
    public Integer minutes, intervalMinutes;
    public Boolean correlation;
  }
  // One approved policy for each purpose, so neither replaces the other.
  public class Settings {
    public Policy pullRequest, inspection;
  }
  @TestVisible
  private static Id pending;
  @TestVisible
  private static String body;
  public static Boolean permitted(AI_Project__c p) {
    if (
      pending == null ||
      pending != p.Id ||
      !(body == null ? p.CI_Config__c == null : body.equals(p.CI_Config__c))
    )
      return false;
    pending = null;
    return true;
  }
  public static String read(Id project) {
    return [
      SELECT CI_Config__c
      FROM AI_Project__c
      WHERE Id = :project
      WITH SYSTEM_MODE
    ]
    .CI_Config__c;
  }
  public static Settings settings(Id project) {
    String raw = read(project);
    if (raw == null)
      return new Settings();
    Map<String, Object> shape = (Map<String, Object>) JSON.deserializeUntyped(
      raw
    );
    if (!shape.containsKey('mode'))
      return (Settings) JSON.deserializeStrict(raw, Settings.class);
    // Values saved before Sprint 8 hold a single policy.
    Settings result = new Settings();
    Policy single = (Policy) JSON.deserializeStrict(raw, Policy.class);
    if (inspects(single.path))
      result.inspection = single;
    else
      result.pullRequest = single;
    return result;
  }
  public static Boolean inspects(String path) {
    return AIWorkspaceInspection.PATH.equals(path);
  }
  public static Boolean unchanged(Id project, Policy approved) {
    Settings current = settings(project);
    Policy p = inspects(approved.path)
      ? current.inspection
      : current.pullRequest;
    return p != null && JSON.serialize(p).equals(JSON.serialize(approved));
  }
  private static AI_Project__c manage(
    Id project,
    String expected,
    Boolean lockRow
  ) {
    AIChangeSet.check(
      FeatureManagement.checkPermission('Manage_AI_Workflows'),
      'CI_MANAGER_REQUIRED'
    );
    return AIProjectGitHubService.checked(project, expected, lockRow, true);
  }
  public static String catalog(Id project, String expected) {
    AI_Project__c p = manage(project, expected, false);
    AIProjectGitHubService.Context ctx = AIProjectGitHubService.resolve(
      project
    );
    List<Map<String, String>> options = new List<Map<String, String>>();
    for (AICiApi.Workflow w : new AICiApi(ctx.owner, ctx.repo).workflows()) {
      if (eligible(w))
        options.add(
          new Map<String, String>{
            'value' => String.valueOf(w.id),
            'label' => AICiGate.clean(w.name) +
            ' (' +
            w.path +
            ')',
            'purpose' => inspects(w.path) ? 'inspection' : 'pullRequest'
          }
        );
    }
    return JSON.serialize(options);
  }
  private static Boolean eligible(AICiApi.Workflow w) {
    return w?.id > 0 &&
      w.state == 'active' &&
      w.path != null &&
      Pattern.matches('\\.github/workflows/[a-zA-Z0-9_.-]+\\.ya?ml', w.path) &&
      !Pattern.compile('(?i)(deploy|release|production|publish)')
        .matcher(w.path + ' ' + w.name)
        .find();
  }
  public static void validate(Policy p) {
    AIChangeSet.check(
      p != null &&
        new Set<String>{ 'MONITOR_EXISTING_RUN', 'DISPATCH_WORKFLOW' }
          .contains(p.mode) &&
        p.workflowId > 0 &&
        p.minutes >= 1 &&
        p.minutes <= 30 &&
        p.intervalMinutes >= 1 &&
        p.intervalMinutes <= 5 &&
        p.intervalMinutes <= p.minutes &&
        (p.correlation != true ||
        p.mode == 'DISPATCH_WORKFLOW'),
      'CI_INVALID_POLICY'
    );
  }
  public static void save(
    Id project,
    String expected,
    String requested,
    Boolean inspection
  ) {
    manage(project, expected, false);
    Policy p = (Policy) JSON.deserializeStrict(requested, Policy.class);
    Policy approved;
    if (p.mode != 'DISABLED') {
      validate(p);
      AIProjectGitHubService.Context ctx = AIProjectGitHubService.resolve(
        project
      );
      p.owner = ctx.owner;
      p.repo = ctx.repo;
      AIGitHubService.Result info = AIGitHubService.getRepository(
        ctx.owner,
        ctx.repo
      );
      AIChangeSet.check(
        info.error == null && info.repository?.id != null,
        'CI_REPOSITORY_REQUIRED'
      );
      p.repositoryId = String.valueOf(info.repository.id);
      AICiApi.Workflow w = new AICiApi(ctx.owner, ctx.repo)
        .workflow(p.workflowId);
      AIChangeSet.check(
        eligible(w) && w.id == p.workflowId,
        'CI_SELECT_ACTIVE_TEST_WORKFLOW'
      );
      AIChangeSet.check(
        inspects(w.path) == (inspection == true) &&
        (inspection != true ||
        p.correlation == true),
        'CI_WORKFLOW_PURPOSE_MISMATCH'
      );
      p.name = AICiGate.clean(w.name);
      p.path = w.path;
      p.blobSha = fingerprint(p, info.repository.default_branch);
      approved = p;
    }
    manage(project, expected, true);
    Settings next = settings(project);
    if (inspection == true)
      next.inspection = approved;
    else
      next.pullRequest = approved;
    String encoded = next.inspection == null &&
      next.pullRequest == null
      ? null
      : JSON.serialize(next);
    pending = project;
    body = encoded;
    try {
      update as system new AI_Project__c(Id = project, CI_Config__c = encoded);
    } finally {
      pending = null;
      body = null;
    }
  }
  public static String fingerprint(Policy p, String ref) {
    AIGitHubService.Result source = AIGitHubService.getFileContents(
      p.owner,
      p.repo,
      p.path,
      ref
    );
    AIChangeSet.check(
      source.error == null && source.file != null,
      'CI_WORKFLOW_FILE_UNAVAILABLE'
    );
    String yaml = source.file.content;
    AIChangeSet.check(
      !Pattern.compile(
          '(?i)(pull_request_target|secrets\\s*[.\\[]|\\bproduction\\b|\\bdeploy\\b)'
        )
        .matcher(yaml)
        .find(),
      'CI_REVIEW_PRIVILEGED_WORKFLOW'
    );
    if (p.mode == 'DISPATCH_WORKFLOW') {
      AIChangeSet.check(
        Pattern.compile(
            '(?m)^\\s*(?:workflow_dispatch\\s*:|on\\s*:\\s*(?:workflow_dispatch|\\[[^\\n]*\\bworkflow_dispatch\\b))'
          )
          .matcher(yaml)
          .find(),
        'CI_WORKFLOW_DISPATCH_REQUIRED'
      );
      if (p.correlation == true)
        AIChangeSet.check(
          yaml.contains('agentops_execution:') &&
          Pattern.compile('(?m)^run-name:.*inputs\\.agentops_execution')
            .matcher(yaml)
            .find(),
          'CI_CORRELATION_INPUT_REQUIRED'
        );
    }
    return AIChangeSet.sha(source.file.sha);
  }
  public static Policy resolve(Id project, AIWorkflowDefinition.Node node) {
    AIProjectGitHubService.Context ctx = AIProjectGitHubService.resolve(
      project
    );
    Settings saved = settings(project);
    Boolean inspect = node.config?.get('inspect') == true;
    Policy p = inspect ? saved.inspection : saved.pullRequest;
    AIChangeSet.check(
      p != null,
      saved.inspection == null &&
        saved.pullRequest == null
        ? 'CI_DISABLED'
        : inspect
            ? 'CI_INSPECTION_POLICY_REQUIRED'
            : 'CI_PULL_REQUEST_POLICY_REQUIRED'
    );
    validate(p);
    AIChangeSet.check(
      p.owner == ctx.owner &&
        p.repo == ctx.repo &&
        p.mode == node.config.get('mode') &&
        (node.config.get('minutes') == null ||
        (Integer) node.config.get('minutes') <= p.minutes) &&
        (node.config.get('correlation') == true) == (p.correlation == true),
      'CI_ACTION_POLICY_MISMATCH'
    );
    return p;
  }
  public static List<String> sources(
    AIWorkflowDefinition d,
    AIWorkflowDefinition.Node n
  ) {
    Map<String, Object> cfg = n.config;
    if (AIQualityGate.enabled(n))
      return new List<String>{ AIQualityGate.configure(d, n).planner };
    if (cfg.get('inspect') == true) {
      Integer extra = AIDebugCycle.options(d, n);
      if (AIPrecheck.enabled(n)) {
        AIPrecheck.configure(d, n);
        AIChangeSet.check(extra == 0, 'PRECHECK_POLICY');
        extra = 1;
      }
      AIChangeSet.check(
        (cfg.size() == 3 ||
          ((cfg.size() == 4 ||
          (cfg.size() == 5 + extra &&
          cfg.get('validation') instanceof String)) &&
          cfg.get('changeSetSourceNodeId') instanceof String)) &&
          cfg.get('mode') == 'DISPATCH_WORKFLOW' &&
          cfg.get('correlation') == true,
        'CI_INVALID_INSPECTION'
      );
      if (cfg.containsKey('changeSetSourceNodeId')) {
        if (cfg.containsKey('validation'))
          AIWorkspaceValidation.selected(
            (String) cfg.get('validation'),
            new Map<String, String>()
          );
        String source = (String) cfg.get('changeSetSourceNodeId');
        AIChangeSet.check(
          d.getNode(source)?.type == 'agent',
          'CI_INVALID_SOURCE'
        );
        return new List<String>{ source };
      }
      return new List<String>();
    }
    String pub = (String) cfg.get('sourceNodeId'),
      pr = (String) cfg.get('pullNodeId');
    AIChangeSet.check(
      new Set<String>{
            'sourceNodeId',
            'pullNodeId',
            'mode',
            'minutes',
            'correlation',
            'analyzeFailure',
            'failurePolicy',
            'analysisNodeId',
            'maxCorrections',
            'failedStep'
          }
          .containsAll(cfg.keySet()) &&
        d.getNode(pub)?.type == 'publishChanges' &&
        new Set<String>{ 'MONITOR_EXISTING_RUN', 'DISPATCH_WORKFLOW' }
          .contains((String) cfg.get('mode')),
      'CI_INVALID_ACTION'
    );
    for (String field : new List<String>{ 'correlation', 'analyzeFailure' })
      AIChangeSet.check(
        !cfg.containsKey(field) || cfg.get(field) instanceof Boolean,
        'CI_INVALID_POLICY'
      );
    AIChangeSet.check(
      cfg.get('correlation') != true || cfg.get('mode') == 'DISPATCH_WORKFLOW',
      'CI_INVALID_INPUT'
    );
    if (cfg.containsKey('minutes'))
      AIChangeSet.check(
        cfg.get('minutes') instanceof Integer &&
          (Integer) cfg.get('minutes') > 0 &&
          (Integer) cfg.get('minutes') <= 30,
        'CI_INVALID_TIMEOUT'
      );
    List<String> refs = new List<String>{ pub };
    if (pr != null) {
      AIWorkflowDefinition.Node source = d.getNode(pr);
      AIChangeSet.check(
        source?.type == 'createPullRequest' &&
          source.config.get('sourceNodeId') == pub,
        'CI_PR_SOURCE'
      );
      refs.add(pr);
    }
    if (cfg.get('analyzeFailure') == true) {
      AIWorkflowDefinition.Node agent = d.getNode(n.transitions.get('failure'));
      AIChangeSet.check(agent?.type == 'agent', 'CI_ANALYSIS_AGENT');
      for (String target : agent.transitions.values()) {
        AIWorkflowDefinition.Node terminal = d.getNode(target);
        AIChangeSet.check(
          terminal?.type == 'end' && terminal.outcome == 'Failed',
          'CI_FAILURE_END_REQUIRED'
        );
      }
    }
    return refs;
  }
}
