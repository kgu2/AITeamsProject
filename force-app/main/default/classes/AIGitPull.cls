public with sharing class AIGitPull {
  public class Request {
    public String title, body, head, base;
    public Boolean draft;
  }
  public class Side {
    public String ref, sha;
    public AIGitHubService.Repository repo;
  }
  public class Pull {
    public Integer prNumber;
    public String title, body, state, merge_commit_sha;
    public Boolean draft, merged;
    public Datetime created_at, merged_at, closed_at;
    public Side head, base;
  }
  public class ChangedFile {
    public String filename, previous_filename, status, sha;
  }
  public class Result {
    public String owner,
      repo,
      repositoryId,
      branch,
      target,
      revision,
      parent,
      digest,
      title,
      url,
      status,
      error,
      mergeSha,
      publicationNode;
    public Id run, approval, publicationStep, version;
    public Integer prNumber;
    public Boolean draft;
    public Datetime created, synced, closed, merged, checked;
  }
  public static Integer retryDelay { get; private set; }
  private static Boolean sending = false;
  public static Boolean authorized() {
    return sending;
  }
  private List<String> path;
  private AIGitPull(Result r) {
    path = new List<String>{ 'repos', r.owner, r.repo, 'pulls' };
  }
  private static void check(Boolean ok, String reason) {
    AIChangeSet.check(ok, reason);
  }
  private Object call(
    List<String> suffix,
    Map<String, String> query,
    Type model,
    Request payload
  ) {
    List<String> parts = path.clone();
    parts.addAll(suffix);
    AIGitHubClient.Response res = new AIGitHubClient.Response();
    Object data;
    if (payload == null)
      data = AIGitHubClient.get(parts, query, model, res);
    else {
      sending = true;
      try {
        data = AIGitHubClient.createPull(parts, payload, res);
      } finally {
        sending = false;
      }
    }
    if (res.error != null) {
      if (res.error.code == 'RATE_LIMITED')
        retryDelay = Math.max(60, res.quota.retryAfter ?? 60);
      String code = res.error.code;
      if (code == 'RATE_LIMITED')
        code = 'HTTP_429';
      if (code == 'SERVER_ERROR')
        code = 'HTTP_503';
      if (code == 'TIMEOUT' || code == 'CALLOUT_FAILED')
        code = 'CONNECT_FAILED';
      if (res.statusCode == 422)
        code = 'CHECK_DRAFT_SUPPORT_OR_PR_CONFLICT';
      throw new AIChangeSet.InvalidException(code);
    }
    return data;
  }
  private Pull fetch(Integer num) {
    check(num > 0, 'INVALID_NUMBER');
    return (Pull) call(
      new List<String>{ String.valueOf(num) },
      null,
      Pull.class,
      null
    );
  }
  private List<Pull> find(Result r) {
    return (List<Pull>) call(
      new List<String>(),
      new Map<String, String>{
        'head' => r.owner +
        ':' +
        r.branch,
        'base' => r.target,
        'state' => 'all',
        'per_page' => '2'
      },
      List<Pull>.class,
      null
    );
  }
  private void compare(Result r, AIChangeSet proposal) {
    String num = String.valueOf(r.prNumber);
    List<AIGitHubService.CommitRef> commits = (List<AIGitHubService.CommitRef>) call(
      new List<String>{ num, 'commits' },
      new Map<String, String>{ 'per_page' => '2' },
      List<AIGitHubService.CommitRef>.class,
      null
    );
    check(
      commits.size() == 1 && commits[0].sha == r.revision,
      'PR_COMMIT_MISMATCH'
    );
    AIPublicationGate.match(
      (List<Object>) JSON.deserializeUntyped(
        JSON.serialize(
          call(
            new List<String>{ num, 'files' },
            new Map<String, String>{ 'per_page' => '6' },
            List<ChangedFile>.class,
            null
          )
        )
      ),
      proposal,
      'PR_FILES_MISMATCH'
    );
  }
  public static String clean(String value, Integer cap) {
    if (String.isBlank(value))
      return 'Not supplied';
    if (
      value.length() > 16000 ||
      AIRepositoryPolicy.sensitive(value) ||
      Pattern.compile(
          '(?i)(?:tests?|suites?|builds?|checks?)\\b.{0,48}\\b(?:passed|passing|successful|green)|(?:passed|passing|successful)\\b.{0,48}\\btests?'
        )
        .matcher(value)
        .find() ||
      Pattern.compile(
          '(?i)(github_pat_|gh[pousr]_|sk-|AKIA|https?://|BEGIN .*KEY|[a-z0-9_+/=-]{32,}|(?:secret|token|password|credential)\\s*[:=]|\\x60{3}|stack trace)'
        )
        .matcher(value)
        .find()
    )
      return 'Withheld';
    return value.replaceAll('[^\\p{L}\\p{N} .,()/:_-]', ' ')
      .replaceAll('\\s+', ' ')
      .trim()
      .left(cap);
  }
  @TestVisible
  private static Request describe(
    AIExecutionContext c,
    Result r,
    AIChangeSet proposal,
    Datetime approved,
    Integer revision,
    String marker,
    AIGitPublication.State s
  ) {
    List<String> evidence = AIPublicationGate.describe(s);
    Map<String, Object> cfg = c.workflow.getNode(c.currentNode).config;
    Request req = new Request();
    req.head = r.branch;
    req.base = r.target;
    req.draft = (Boolean) cfg.get('draft') ?? true;
    String name = clean(c.requirement.Name, 150);
    String title = (String) cfg.get('titleTemplate');
    req.title = String.isBlank(title)
      ? name
      : clean(
          title.replace('{requirement}', name)
            .replace('{run}', String.valueOf(c.runId)),
          200
        );
    check(String.isNotBlank(req.title), 'EMPTY_TITLE');
    List<String> lines = new List<String>();
    String intro = (String) cfg.get('descriptionTemplate');
    if (String.isNotBlank(intro))
      lines.add(
        clean(
          intro.replace('{requirement}', name)
            .replace('{run}', String.valueOf(c.runId)),
          1500
        )
      );
    lines.add(
      '## Requirement summary\n' + clean(c.requirement.Description__c, 900)
    );
    lines.add(
      '## Acceptance criteria\n' +
      clean(c.requirement.Acceptance_Criteria__c, 900)
    );
    lines.add(
      '## Implementation summary (AI-generated)\n' +
      clean(proposal.summary, 800)
    );
    lines.add('## Changed files');
    for (AIChangeSet.Change f : proposal.files)
      lines.add('- ' + f.operation + ' ' + clean(f.path, 240));
    Map<String, String> sections = new Map<String, String>{
      'Technical design' => 'Not supplied',
      'QA assessment' => 'Not supplied',
      'Code review assessment' => 'Not supplied'
    };
    Set<String> extra = new Set<String>();
    if (cfg.get('contextNodeIds') != null)
      for (Object item : (List<Object>) cfg.get('contextNodeIds'))
        extra.add((String) item);
    for (AIWorkflowDefinition.Node node : c.workflow.nodes) {
      AIExecutionContext.NodeOutput out = c.outputs.get(node.id);
      if (
        node.type != 'agent' ||
        out?.outcome != 'success' ||
        out.proposalHash != null
      )
        continue;
      String role = (node.agentKey +
        ' ' +
        node.label +
        ' ' +
        c.agents.get(node.agentKey)?.Agent_Role__c)
        .toLowerCase();
      String section = role.contains('architect')
        ? 'Technical design'
        : role.contains('review')
            ? 'Code review assessment'
            : role.contains('qa') || role.contains('quality')
                ? 'QA assessment'
                : null;
      if (section == null && extra.contains(node.id))
        section = 'Context ' + clean(node.id, 60);
      if (
        section != null &&
        !sections.containsKey(section) &&
        sections.size() >= 9
      )
        continue;
      if (section != null)
        sections.put(section, clean(c.getOutput(node.id), 550));
    }
    // Recorded evidence replaces agent claims about the same activity.
    if (!evidence.isEmpty()) {
      sections.remove('QA assessment');
      sections.remove('Code review assessment');
    }
    for (String section : sections.keySet())
      lines.add('## ' + section + ' (AI-generated)\n' + sections.get(section));
    lines.add(
      '## Human approval\nApproved ' +
        approved.formatGMT('yyyy-MM-dd HH:mm:ss') +
        ' UTC. Revision ' +
        (revision ?? 0) +
        '.' +
        (s == null ? '' : ' Approval reference ' + s.approval + '.')
    );
    if (evidence.isEmpty())
      lines.add('## Testing status\nAgentOps did not run automated tests.');
    else
      lines.addAll(evidence);
    if (s?.identity != null)
      lines.add(AIPublicationGate.identityText(s));
    lines.add('## AgentOps execution\n' + marker);
    req.body = String.join(lines, '\n\n');
    check(req.body.length() <= 16000, 'DESCRIPTION_LIMIT');
    return req;
  }
  @TestVisible
  private static void sync(Result r, Pull p, Boolean initial) {
    check(
      p != null &&
        p.prNumber == r.prNumber &&
        p.draft != null &&
        p.created_at != null &&
        p.merged != null &&
        (p.state == 'open' ||
        p.state == 'closed'),
      'INVALID_RESPONSE'
    );
    r.title = clean(p.title, 200);
    r.draft = p.draft;
    r.created = p.created_at;
    r.closed = p.closed_at;
    r.merged = p.merged_at;
    r.mergeSha = p.merged ? p.merge_commit_sha : null;
    r.synced = System.now();
    r.error = null;
    r.status = p.merged
      ? 'Merged'
      : p.state == 'closed' ? 'Closed' : p.draft ? 'Draft' : 'Open';
    for (Side side : new List<Side>{ p.head, p.base }) {
      if (
        side?.repo?.id == null ||
        String.valueOf(side.repo.id) != r.repositoryId ||
        side.repo.full_name != r.owner + '/' + r.repo
      )
        r.error = 'REPOSITORY_MISMATCH';
    }
    if (
      !r.branch.equals(p.head?.ref) ||
      !r.target.equals(p.base?.ref) ||
      r.revision != p.head?.sha
    )
      r.error = 'BRANCH_OR_HEAD_CHANGED';
    if ((initial || p.state == 'open') && r.parent != p.base?.sha)
      r.error = 'BASE_ADVANCED_REFRESH_PROPOSAL';
    if (r.error != null)
      r.status = 'Out of Sync';
  }
  public static Result verifyExisting(Result prior, String revision) {
    Result r = (Result) JSON.deserialize(JSON.serialize(prior), Result.class);
    r.revision = revision;
    sync(r, new AIGitPull(r).fetch(r.prNumber), true);
    check(
      r.error == null && (r.status == 'Open' || r.status == 'Draft'),
      'CORRECTIVE_PR_CHANGED'
    );
    return r;
  }
  public static AINodeResult continuePull(
    Result prior,
    AIGitPublication.State s
  ) {
    Result r = verifyExisting(prior, s.revision);
    r.approval = s.approval;
    r.publicationStep = s.publicationStep;
    r.version = s.version;
    r.digest = s.digest;
    r.checked = r.synced;
    AINodeResult result = new AINodeResult('success');
    result.output.text = JSON.serialize(r);
    result.output.proposalHash = AIChangeSet.hash(result.output.text);
    result.metadata.put('pull', result.output.text);
    return result;
  }
  public static AINodeResult process(
    AIExecutionContext c,
    AIGitPublication.State s,
    AIChangeSet proposal,
    Datetime approved,
    Integer revision
  ) {
    AIGitAction.current(c);
    Result r = new Result();
    r.run = s.run;
    r.owner = s.snap.owner;
    r.repo = s.snap.repo;
    r.repositoryId = s.repositoryId;
    r.branch = s.branch;
    r.target = s.snap.branch;
    r.revision = s.revision;
    r.parent = s.snap.commitSha;
    r.approval = s.approval;
    r.version = s.version;
    r.digest = s.digest;
    r.publicationStep = s.publicationStep;
    r.publicationNode = (String) c.workflow.getNode(c.currentNode)
      .config.get('sourceNodeId');
    String marker =
      'AgentOps ' +
      r.run +
      ' / ' +
      AIChangeSet.hash(
        c.pullNonce +
          '|' +
          s.publicationStep +
          '|' +
          s.digest +
          '|' +
          s.revision
      );
    AIGitPull api = new AIGitPull(r);
    Request payload = describe(c, r, proposal, approved, revision, marker, s);
    List<Pull> found = api.find(r);
    check(found.size() <= 1, 'MULTIPLE_PR_CONFLICT');
    if (found.isEmpty()) {
      // A retargeted PR must not be replaced by a second PR for the same head.
      List<Pull> other = (List<Pull>) api.call(
        new List<String>(),
        new Map<String, String>{
          'head' => r.owner +
          ':' +
          r.branch,
          'state' => 'all',
          'per_page' => '1'
        },
        List<Pull>.class,
        null
      );
      check(other.isEmpty(), 'RETARGETED_PR_CONFLICT');
      check(c.reconcileOnly != true, 'PR_UNCONFIRMED_CHECK_GITHUB');
      AIGitAction.current(c);
      AIGitPublication.beforePull(c, s);
      c.reconcileOnly = true;
      try {
        Pull created = (Pull) api.call(
          new List<String>(),
          null,
          Pull.class,
          payload
        );
        r.prNumber = created.prNumber;
        if (r.prNumber > 0)
          c.externalReceipt =
            'GitHub returned PR https://github.com/' +
            r.owner +
            '/' +
            r.repo +
            '/pull/' +
            r.prNumber +
            ' | Verify in GitHub';
      } catch (AIChangeSet.InvalidException ex) {
        // A definitive rejection authorizes a later attempt to search again and create.
        if (
          new Set<String>{ 'FORBIDDEN', 'UNAUTHORIZED', 'HTTP_429' }
            .contains(ex.getMessage())
        )
          c.reconcileOnly = false;
        if (
          !AIRetryService.transientCode(ex.getMessage()) &&
          ex.getMessage() != 'CHECK_DRAFT_SUPPORT_OR_PR_CONFLICT'
        )
          throw ex;
        found = api.find(r);
        check(found.size() == 1, ex.getMessage());
        r.prNumber = found[0].prNumber;
      }
    } else
      r.prNumber = found[0].prNumber;
    Pull actual = api.fetch(r.prNumber);
    check(actual.body?.endsWith(marker) == true, 'UNRELATED_PR_CONFLICT');
    sync(r, actual, true);
    check(r.error == null, r.error);
    check(
      r.status != 'Closed' && r.status != 'Merged',
      'PR_ALREADY_' + r.status.toUpperCase()
    );
    check(r.draft == payload.draft, 'PR_DRAFT_MISMATCH');
    api.compare(r, proposal);
    r.checked = r.synced;
    r.url =
      'https://github.com/' +
      r.owner +
      '/' +
      r.repo +
      '/pull/' +
      r.prNumber;
    AINodeResult result = new AINodeResult('success');
    c.externalReceipt = 'Verified PR ' + r.url + ' | ' + r.revision;
    result.publicationResult = AIPublicationGate.result(s, r, null);
    result.output.text = JSON.serialize(r);
    result.output.proposalHash = AIChangeSet.hash(result.output.text);
    result.metadata.put('pull', result.output.text);
    return result;
  }
  private static Boolean saving = false;
  public static Boolean refreshing() {
    return saving;
  }
  public static String status(Id runId, Id stepId, Boolean refresh) {
    AI_Step_Run__c step = [
      SELECT Output__c
      FROM AI_Step_Run__c
      WHERE
        Id = :stepId
        AND Run__c = :runId
        AND Node_Type__c = 'createPullRequest'
        AND Status__c = 'Completed'
      WITH USER_MODE
    ];
    Map<String, Object> env = (Map<String, Object>) JSON.deserializeUntyped(
      step.Output__c
    );
    Map<String, Object> meta = (Map<String, Object>) env.get('metadata');
    String raw = (String) meta.get('pull');
    if (refresh != true)
      return raw;
    Result r = (Result) JSON.deserialize(raw, Result.class);
    check(r.run == runId, 'INVALID_RUN');
    try {
      AIGitPublication.refreshable(r);
      AIGitPull api = new AIGitPull(r);
      Pull live = api.fetch(r.prNumber);
      sync(r, live, false);
      if (r.error == 'BRANCH_OR_HEAD_CHANGED') {
        AIExecutionContext ctx = AIExecutionContext.load(
          AIRunService.state(runId)
        );
        if (
          ctx.fix?.pull.prNumber == r.prNumber &&
          ctx.outputs.get(ctx.fix.publication)?.outcome == 'success'
        ) {
          AIGitPublication.State published = (AIGitPublication.State) JSON.deserialize(
            ctx.getOutput(ctx.fix.publication),
            AIGitPublication.State.class
          );
          if (
            published.revision == live.head?.sha &&
            published.branch.equals(r.branch) &&
            published.run == runId
          ) {
            Result latest = verifyExisting(r, published.revision);
            r.error = null;
            r.status = 'Superseded by approved correction';
          }
        }
      }
    } catch (AIChangeSet.InvalidException e) {
      r.status = 'Failed';
      r.error = e.getMessage();
    }
    r.checked = System.now();
    AI_Step_Run__c fresh = [
      SELECT Output__c
      FROM AI_Step_Run__c
      WHERE Id = :stepId
      WITH USER_MODE
      FOR UPDATE
    ];
    check(fresh.Output__c.equals(step.Output__c), 'STALE_REFRESH');
    raw = JSON.serialize(r);
    meta.put('pull', raw);
    fresh.Output__c = JSON.serialize(env);
    saving = true;
    try {
      update as user fresh;
    } finally {
      saving = false;
    }
    return raw;
  }
}
