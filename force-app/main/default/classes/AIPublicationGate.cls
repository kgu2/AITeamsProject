// Final approval rules. Derives required gates from the workflow snapshot, binds
// them to one implementation and checks published content against it.
// AIGitPublication and AIGitPull remain the only code that writes to GitHub.
public with sharing class AIPublicationGate {
  public static final String PASSED = 'Passed',
    BLOCKED = 'Blocked',
    LATER = 'Later',
    SKIPPED = 'Not on this route',
    ADVISORY = 'Read by approver';
  private static final Set<String> MANDATORY = new Set<String>{
    'application',
    'validation',
    'qa',
    'review'
  };
  public class Gate {
    public String kind, node, label, status, detail, digest;
    public Id step, approval, version;
  }
  public static final Map<String, String> guidance = new Map<String, String>{
    'MISSING_DESIGN_APPROVAL' => 'A required design approval is missing. Request changes or start a new run.',
    'DESIGN_APPROVAL_CHANGED' => 'The design approval no longer matches this implementation. Request changes or start a new run.',
    'MISSING_VALIDATION' => 'Required Developer validation has no passing result for this implementation. Request changes or start a new run.',
    'STALE_VALIDATION' => 'Developer validation belongs to another implementation. Request changes or start a new run.',
    'MISSING_QA' => 'Required independent QA has no passing result for this implementation. Request changes or start a new run.',
    'STALE_QA' => 'QA evidence belongs to another implementation or did not pass. Request changes or start a new run.',
    'MISSING_REVIEW' => 'The required code review is incomplete. Request changes or start a new run.',
    'STALE_REVIEW' => 'The code review covers another implementation. Request changes or start a new run.',
    'BLOCKING_FINDINGS' => 'The code review has unresolved blocking findings. Request changes.',
    'STALE_RESULTS' => 'An upstream result changed after this evidence was produced. Start a new run.',
    'IMPLEMENTATION_CHANGED' => 'The implementation or its evidence changed. Refresh the review and check the current version.',
    'REVIEW_REFRESH_REQUIRED' => 'This screen shows an earlier implementation. Refresh the review before deciding.',
    'INVALID_BINDING' => 'The saved approval identity is inconsistent. Start a new run.',
    'INVALID_APPROVAL' => 'This approval is no longer valid for the current user or project. Refresh the review.',
    'APPROVAL_RENEWAL_REQUIRED' => 'This approval predates the required evidence checks. Start a new run and approve it again.',
    'GATES_AFTER_APPROVAL' => 'Required checks run after this approval. Publish from the final approval instead.',
    'APPROVAL_REQUIRED' => 'No valid approval for this implementation. Nothing was published.',
    'APPROVAL_MISMATCH' => 'The approval covers another implementation. Nothing was published.',
    'ASSIGNED_APPROVER_REQUIRED' => 'Only the assigned approver can publish their recorded approval.',
    'COMPLETED_RUN_REQUIRED' => 'The run is not eligible for publication.',
    'PROJECT_CHANGED_OR_DENIED' => 'The project connection changed or access was removed. Start a new run.',
    'SUPERSEDED_GATE' => 'A later approval replaced this one. Use the latest approval.',
    'PUBLICATION_CLOSED' => 'This approval was already published or stopped, or its workflow publishes automatically.',
    'JOB_ACTIVE' => 'Publication is already in progress for this approval.',
    'RETRY_LIMIT' => 'Publication retry limit reached. Inspect the feature branch and start a new run.',
    'ARTIFACT_REPLACED' => 'The approved artifact was replaced. Publication never substitutes another version. Start a new run.',
    'ARTIFACT_CHANGED' => 'The approved artifact no longer matches its hash. Start a new run.',
    'DEBUG_ARTIFACT_CHANGED' => 'Approved evidence no longer matches its hash. Start a new run.',
    'REPOSITORY_MISMATCH' => 'The artifact belongs to another repository. Start a new run.',
    'REPOSITORY_CHANGED' => 'The connected repository changed. Start a new run.',
    'PROTECTED_OR_CHANGED_REPOSITORY' => 'The repository changed or the publication branch is protected. Check the project connection.',
    'BASE_ADVANCED_REFRESH_PROPOSAL' => 'Target branch changed since approval. Start a new run and review the new proposal before publishing. Validation, QA, review and approval must be repeated.',
    'BRANCH_EXISTS_START_NEW_RUN' => 'The publication branch already exists and this publication did not create it. It was left unchanged. Inspect it, then start a new run.',
    'UNEXPECTED_BRANCH_HEAD' => 'The publication branch contains unexpected changes. They were left unchanged. Inspect the branch, then start a new run.',
    'REF_MISMATCH' => 'The publication branch does not point to the approved commit. Inspect the branch before continuing.',
    'COMMIT_MISMATCH' => 'The commit does not match the approved base and content. Inspect the branch before continuing.',
    'COMPARE_MISMATCH' => 'Published files differ from the approved files. Do not merge. Inspect the branch.',
    'CONTENT_MISMATCH' => 'Content prepared on GitHub differs from the validated implementation. Do not merge. Start a new run.',
    'PR_FILES_MISMATCH' => 'Pull request files differ from the approved files. Do not merge. Inspect the pull request.',
    'PR_COMMIT_MISMATCH' => 'The pull request contains unexpected commits. Do not merge. Inspect the pull request.',
    'UNRELATED_PR_CONFLICT' => 'An existing pull request does not belong to this approval. It was left unchanged.'
  };
  public static String explain(String code) {
    return guidance.containsKey(code) ? code + '. ' + guidance.get(code) : code;
  }
  private static void check(Boolean ok, String code) {
    AIChangeSet.check(ok, code);
  }

  // Workflow rules. Agent output cannot select which gates apply.
  private static String kind(
    AIWorkflowDefinition.Node n,
    String producer,
    Set<String> before,
    Set<String> after
  ) {
    if (n.type == 'approval')
      return before.contains(n.id) ? 'design' : null;
    if (n.type == 'runAutomatedTests') {
      if (AIPrecheck.enabled(n))
        return AIPrecheck.source(n) == producer ? 'checks' : null;
      if (AIQualityGate.enabled(n))
        return 'qa';
      if (
        n.config.get('inspect') != true ||
        n.config.get('changeSetSourceNodeId') != producer
      )
        return null;
      return n.config.containsKey('validation') ? 'validation' : 'application';
    }
    if (n.type != 'agent' || n.id == producer || !after.contains(n.id))
      return null;
    return AIFeedback.targets(n).isEmpty() ? 'advisory' : 'review';
  }
  private static List<Gate> required(AIWorkflowDefinition d, String producer) {
    Set<String> before = AIFeedback.upstream(d, producer);
    Set<String> after = AIFeedback.downstream(d, producer);
    Set<String> planners = new Set<String>();
    for (AIWorkflowDefinition.Node n : d.nodes)
      if (AIQualityGate.enabled(n))
        planners.add((String) n.config.get('qaSourceNodeId'));
    List<Gate> gates = new List<Gate>();
    for (AIWorkflowDefinition.Node n : d.nodes) {
      String kind = kind(n, producer, before, after);
      if (kind == null || planners.contains(n.id))
        continue;
      Gate g = new Gate();
      g.kind = kind;
      g.node = n.id;
      g.label = (n.label ?? n.id).left(80);
      gates.add(g);
    }
    return gates;
  }
  // Every route to a publishing approval must pass all implementation gates.
  public static void configure(AIWorkflowDefinition d) {
    for (AIWorkflowDefinition.Node pub : d.nodes) {
      if (pub.type != 'publishChanges')
        continue;
      String approval = (String) pub.config.get('sourceNodeId');
      Object producer = d.getNode(approval)
        ?.config.get('changeSetSourceNodeId');
      if (!(producer instanceof String))
        continue;
      for (Gate g : required(d, (String) producer))
        check(
          !MANDATORY.contains(g.kind) ||
          (AIFeedback.downstream(d, g.node).contains(approval) &&
          !AIFeedback.walk(d, d.startNode, g.node, false).contains(approval)),
          'PUBLICATION_GATE_ORDER'
        );
    }
  }

  // Current evidence for one approval. Missing evidence blocks, it is never inferred.
  private static List<Gate> evaluate(
    AIExecutionContext c,
    String approvalNode,
    AIGitPublication.State s
  ) {
    Set<String> before = AIFeedback.upstream(c.workflow, approvalNode);
    List<Gate> gates = new List<Gate>();
    for (Gate g : required(c.workflow, s.producer))
      if (g.kind != 'advisory' || before.contains(g.node))
        gates.add(g);
    List<Id> decisions = new List<Id>();
    for (Gate g : gates) {
      if (!before.contains(g.node)) {
        g.status = LATER;
        continue;
      }
      AIExecutionContext.NodeOutput o = c.outputs.get(g.node);
      g.step = o?.stepId;
      g.version = o?.versionId;
      g.digest = o?.proposalHash ?? o?.digest;
      Boolean ok = o?.stepId != null && o.outcome == 'success';
      if (g.kind == 'checks') {
        // Shown to the approver. Failed tests are a warning, not a block.
        g.status = ok ? c.precheck.status : SKIPPED;
        g.detail = ok ? c.precheck.detail : null;
      } else if (g.kind == 'advisory') {
        g.status = ok ? ADVISORY : SKIPPED;
      } else if (g.kind == 'design') {
        if (o?.outcome == 'approved' && o.stepId != null) {
          g.status = PASSED;
          decisions.add(o.stepId);
          subject(c, g);
        } else {
          g.status = o == null &&
            AIFeedback.walk(c.workflow, c.workflow.startNode, g.node, false)
              .contains(s.producer)
            ? SKIPPED
            : BLOCKED;
          g.detail = g.status == BLOCKED ? 'MISSING_DESIGN_APPROVAL' : null;
        }
      } else {
        ok =
          ok &&
          g.version != null &&
          g.digest != null &&
          (g.kind != 'qa' ||
          c.qa?.outcome == 'Passed');
        g.status = ok ? PASSED : BLOCKED;
        g.detail = ok
          ? null
          : g.kind == 'qa'
              ? 'MISSING_QA'
              : g.kind == 'review' ? 'MISSING_REVIEW' : 'MISSING_VALIDATION';
      }
    }
    if (!decisions.isEmpty()) {
      Map<Id, Id> approvals = new Map<Id, Id>();
      for (AI_Approval__c row : [
        SELECT Id, Step_Run__c
        FROM AI_Approval__c
        WHERE
          Run__c = :c.runId
          AND Step_Run__c IN :decisions
          AND Status__c = 'Approved'
        WITH SYSTEM_MODE
      ])
        approvals.put(row.Step_Run__c, row.Id);
      for (Gate g : gates)
        if (g.kind == 'design' && g.status == PASSED) {
          g.approval = approvals.get(g.step);
          if (g.approval == null) {
            g.status = BLOCKED;
            g.detail = 'MISSING_DESIGN_APPROVAL';
          }
        }
    }
    return gates;
  }
  // The latest agent result that a design approval covered.
  private static AIExecutionContext.NodeOutput subject(
    AIExecutionContext c,
    Gate g
  ) {
    List<String> agents = new List<String>();
    for (String key : AIFeedback.upstream(c.workflow, g.node))
      if (
        c.workflow.getNode(key)?.type == 'agent' &&
        c.outputs.get(key)?.outcome == 'success'
      )
        agents.add(key);
    agents.sort();
    for (String key : agents) {
      Set<String> next = AIFeedback.downstream(c.workflow, key);
      Boolean nearest = true;
      for (String other : agents)
        nearest = nearest && (other == key || !next.contains(other));
      if (nearest) {
        AIExecutionContext.NodeOutput o = c.outputs.get(key);
        g.version = o.versionId;
        g.digest = o.proposalHash ?? o.digest ??
          (o.text == null ? null : AIChangeSet.hash(o.text));
        return o;
      }
    }
    return null;
  }
  private static Gate copy(Gate g) {
    Gate result = new Gate();
    result.node = g.node;
    return result;
  }
  private static String excerpt(String value, Integer size) {
    return String.isBlank(value) || AIApprovalService.sensitive(value)
      ? null
      : value.trim().left(size);
  }
  public static void bind(
    AIExecutionContext c,
    String approvalNode,
    AIGitPublication.State s
  ) {
    for (String key : c.outputs.keySet())
      if (c.outputs.get(key).stepId == s.source)
        s.producer = key;
    s.gates = evaluate(c, approvalNode, s);
    s.workflow = c.metadata.get('version');
    s.workflowHash = AIChangeSet.hash(JSON.serialize(c.workflow));
    s.attempt = c.debugging?.latest()?.ordinal ??
      (c.outputs.get(s.producer)?.revisionNumber ?? 0) + 1;
    s.requirementText = excerpt(
      c.requirement.Name +
        '\n' +
        (c.requirement.Description__c ?? '') +
        '\n' +
        (c.requirement.Acceptance_Criteria__c ?? ''),
      1500
    );
    for (Gate g : s.gates) {
      if (g.status != PASSED)
        continue;
      if (g.kind == 'validation' || g.kind == 'application') {
        AICiGate.Report proof = report(g.version, g.digest);
        s.validationReport = g.version;
        s.validationHash = g.digest;
        s.verifiedPatch = patch(c, proof);
        s.patchHash = proof.plan?.implementationHash ??
          proof.execution?.implementationHash;
        s.expectedTree = proof.plan?.treeSha ?? proof.execution?.treeSha;
      } else if (g.kind == 'design') {
        AIExecutionContext.NodeOutput o = subject(c, copy(g));
        if (o != null)
          s.design = excerpt(
            o.versionId == null ? o.text : AIRemediation.file(o.versionId),
            1500
          );
      }
    }
    s.revisions = new List<String>();
    if (c.debugging != null)
      for (AIDebugCycle.Attempt a : c.debugging.history)
        s.revisions.add(
          'Implementation ' +
            a.ordinal +
            ' · ' +
            a.status +
            (a.classification == null ? '' : ' · ' + a.classification)
        );
    if (c.feedback != null)
      for (AIFeedback.Cycle y : c.feedback.history)
        s.revisions.add(
          'Feedback cycle ' +
            y.ordinal +
            ' · ' +
            y.source +
            ' → ' +
            y.target +
            ' · ' +
            y.category +
            ' · ' +
            y.outcome
        );
    while (s.revisions.size() > 40)
      s.revisions.remove(0);
    s.identity = fingerprint(s);
  }
  private static Id patch(AIExecutionContext c, AICiGate.Report proof) {
    return proof.plan?.versionId ??
      (Id) c.metadata.get('implementationVersionId');
  }
  private static AICiGate.Report report(Id version, String digest) {
    return (AICiGate.Report) JSON.deserialize(
      AIDebugCycle.read(version, digest),
      AICiGate.Report.class
    );
  }
  // Covers every value that decides what is published and why it was allowed.
  public static String fingerprint(AIGitPublication.State s) {
    List<String> reviews = new List<String>();
    if (s.reviews != null)
      for (String key : s.reviews.keySet())
        reviews.add(key + ':' + s.reviews.get(key));
    reviews.sort();
    return AIChangeSet.hash(
      JSON.serialize(
        new List<Object>{
          s.approval,
          s.run,
          s.requirement,
          s.workflow,
          s.workflowHash,
          s.source,
          s.version,
          s.digest,
          s.attempt,
          s.repositoryId,
          s.snap.owner,
          s.snap.repo,
          s.snap.branch,
          s.snap.commitSha,
          s.snap.treeSha,
          s.branch,
          s.verifiedPatch,
          s.patchHash,
          s.expectedTree,
          s.validationReport,
          s.validationHash,
          s.qaReport,
          s.qaHash,
          s.basis,
          reviews,
          s.gates,
          s.previousApproval,
          s.correctionAttempt
        }
      )
    );
  }
  // Compare the saved snapshot with the live run, not with an earlier check.
  public static void current(
    AIExecutionContext c,
    String approvalNode,
    AIGitPublication.State s
  ) {
    AIExecutionContext.NodeOutput source = c.outputs.get(s.producer);
    check(
      source?.stepId == s.source &&
        source.versionId == s.version &&
        s.digest.equals(source.proposalHash) &&
        s.workflowHash == AIChangeSet.hash(JSON.serialize(c.workflow)) &&
        JSON.serialize(evaluate(c, approvalNode, s))
          .equals(JSON.serialize(s.gates)),
      'IMPLEMENTATION_CHANGED'
    );
    if (c.feedback != null)
      AIFeedback.assertCurrent(c);
  }
  // Re-read saved evidence. Called with the exact change-set artifact checks.
  public static void verify(AIGitPublication.State s) {
    if (s.gates == null)
      return;
    check(s.identity == fingerprint(s), 'INVALID_BINDING');
    Set<Id> decisions = new Set<Id>();
    for (Gate g : s.gates) {
      if (g.status != PASSED)
        continue;
      if (g.kind == 'design')
        decisions.add(g.approval);
      else if (g.kind == 'qa')
        check(g.version == s.qaReport && g.digest == s.qaHash, 'STALE_QA');
      else if (g.kind == 'review')
        check(
          s.reviews?.get(String.valueOf(g.version)) == g.digest,
          'STALE_REVIEW'
        );
      else {
        check(
          g.version == s.validationReport && g.digest == s.validationHash,
          'STALE_VALIDATION'
        );
        AICiGate.Report proof = report(g.version, g.digest);
        check(
          proof.phase == 'COMPLETED' &&
            proof.runId == s.run &&
            proof.stepId == g.step &&
            proof.sourceStep == s.source &&
            proof.artifactVersion == s.version &&
            proof.sourceHash == s.digest &&
            proof.published == s.snap.commitSha &&
            proof.repositoryId == s.repositoryId &&
            s.expectedTree != null &&
            s.expectedTree ==
            (proof.plan?.treeSha ?? proof.execution?.treeSha) &&
            s.patchHash ==
            (proof.plan?.implementationHash ??
              proof.execution?.implementationHash),
          'STALE_VALIDATION'
        );
        check(
          proof.plan == null ||
          (proof.plan.versionId == s.verifiedPatch &&
          proof.plan.baseCommit == s.snap.commitSha &&
          proof.execution?.validation?.implementationHash == s.patchHash),
          'STALE_VALIDATION'
        );
        AIDebugCycle.read(s.verifiedPatch, s.patchHash);
      }
    }
    if (!decisions.isEmpty())
      check(
        [
          SELECT COUNT()
          FROM AI_Approval__c
          WHERE Id IN :decisions AND Run__c = :s.run AND Status__c = 'Approved'
          WITH SYSTEM_MODE
        ] == decisions.size(),
        'DESIGN_APPROVAL_CHANGED'
      );
  }
  public static void ready(AIGitPublication.State s) {
    if (s.gates != null)
      for (Gate g : s.gates)
        check(g.status != BLOCKED, g.detail);
  }
  // The run's own workflow snapshot decides which evidence publication needs.
  public static void publishable(
    AIGitPublication.State s,
    AIWorkflowDefinition d,
    String approvalNode
  ) {
    Object source = d.getNode(approvalNode)
      ?.config.get('changeSetSourceNodeId');
    String producer = s.producer ??
      (source instanceof String ? (String) source : null);
    if (producer == null)
      return;
    Map<String, Gate> held = new Map<String, Gate>();
    if (s.gates != null)
      for (Gate g : s.gates)
        held.put(g.node, g);
    for (Gate g : required(d, producer)) {
      if (!MANDATORY.contains(g.kind))
        continue;
      Gate saved = held.get(g.node);
      check(saved != null, 'APPROVAL_RENEWAL_REQUIRED');
      check(saved.status != LATER, 'GATES_AFTER_APPROVAL');
      check(
        saved.kind == g.kind && saved.status == PASSED,
        saved.detail ?? 'IMPLEMENTATION_CHANGED'
      );
    }
    ready(s);
  }

  // Exact content checks.
  public static String blobSha(String content) {
    Blob data = Blob.valueOf(content);
    return EncodingUtil.convertToHex(
      Crypto.generateDigest(
        'SHA1',
        EncodingUtil.convertFromHex(
          EncodingUtil.convertToHex(Blob.valueOf('blob ' + data.size())) +
            '00' +
            EncodingUtil.convertToHex(data)
        )
      )
    );
  }
  // GitHub may report a deletion and a similar creation as one rename.
  public static void match(
    List<Object> files,
    AIChangeSet proposal,
    String code
  ) {
    Map<String, String> actual = new Map<String, String>();
    if (files != null)
      for (Object item : files) {
        Map<String, Object> f = (Map<String, Object>) item;
        String status = (String) f.get('status');
        check(
          new Set<String>{ 'added', 'modified', 'removed', 'renamed' }
            .contains(status),
          code
        );
        if (status == 'renamed')
          actual.put((String) f.get('previous_filename'), 'removed');
        actual.put(
          (String) f.get('filename'),
          status == 'removed'
            ? status
            : (status == 'modified' ? 'UPDATE ' : 'CREATE ') +
              (String) f.get('sha')
        );
      }
    check(actual.size() == proposal.files.size(), code);
    for (AIChangeSet.Change f : proposal.files)
      check(
        (f.operation == 'DELETE'
            ? 'removed'
            : f.operation + ' ' + blobSha(f.content))
          .equals(actual.get(f.path)),
        code
      );
  }

  // Trusted evidence for the review screen, pull request and result.
  public class Evidence {
    public List<Gate> gates;
    public List<Map<String, String>> checks = new List<Map<String, String>>();
    public List<Map<String, String>> cases = new List<Map<String, String>>();
    public List<AIFeedback.Review> reviews = new List<AIFeedback.Review>();
    public List<String> limitations = new List<String>();
    public String diff, qaSummary, problem;
    public Boolean ready;
  }
  public static Evidence evidence(AIGitPublication.State s) {
    Evidence e = new Evidence();
    e.gates = s.gates;
    if (s.gates == null) {
      e.limitations.add(
        'This approval was opened before readiness checks were recorded.'
      );
      return e;
    }
    Set<String> ran = new Set<String>();
    for (Gate g : s.gates) {
      if (g.kind == 'checks' && g.version != null)
        ran.addAll(
          operations(e, report(g.version, g.digest), 'Checks before approval')
        );
      if (g.status != PASSED)
        continue;
      if (g.kind == 'validation')
        ran.addAll(
          operations(e, report(g.version, g.digest), 'Developer validation')
        );
      else if (g.kind == 'qa') {
        AICiGate.Report proof = report(g.version, g.digest);
        ran.addAll(operations(e, proof, 'Independent QA'));
        e.qaSummary = proof.qa.summary;
        if (String.isNotBlank(proof.qa.limitations))
          e.limitations.add(proof.qa.limitations);
        for (AIQualityGate.Scenario t : proof.qa.cases)
          e.cases.add(
            new Map<String, String>{
              'id' => t.caseId,
              'criterion' => t.criterion,
              'requirement' => t.requirement,
              'description' => t.description,
              'status' => t.status,
              'expected' => t.expectedJson,
              'actual' => t.actual,
              'defect' => t.defect
            }
          );
      } else if (g.kind == 'review')
        e.reviews.add(
          (AIFeedback.Review) JSON.deserialize(
            AIDebugCycle.read(g.version, g.digest),
            AIFeedback.Review.class
          )
        );
    }
    if (s.verifiedPatch != null)
      e.diff = AIDebugCycle.read(s.verifiedPatch, s.patchHash);
    Map<String, String> known = new Map<String, String>{
      'unit' => 'unit tests',
      'lint' => 'lint',
      'build' => 'build',
      'analyze' => 'static analysis',
      'apex' => 'Apex tests',
      'org' => 'Salesforce org validation'
    };
    List<String> missing = new List<String>();
    for (String key : known.keySet())
      if (!ran.contains(key))
        missing.add(known.get(key));
    if (!missing.isEmpty())
      e.limitations.add('Not executed: ' + String.join(missing, ', ') + '.');
    return e;
  }
  private static Set<String> operations(
    Evidence e,
    AICiGate.Report proof,
    String source
  ) {
    Set<String> ran = new Set<String>();
    if (proof.execution?.validation?.operations != null)
      for (
        AIWorkspaceValidation.Operation op : proof.execution.validation.operations
      ) {
        if (new Set<String>{ 'passed', 'failed' }.contains(op.status))
          ran.add(op.operation);
        if (!Pattern.matches('qa[0-9]+', op.operation))
          e.checks.add(
            new Map<String, String>{
              'id' => source + op.operation,
              'source' => source,
              'name' => op.operation,
              'status' => op.status,
              'detail' => AIPrecheck.text(op)
            }
          );
      }
    return ran;
  }
  // Pull request text. Names and statuses only, never logs, inputs or outputs.
  public static List<String> describe(AIGitPublication.State s) {
    List<String> lines = new List<String>();
    if (s?.gates == null)
      return lines;
    Evidence e = evidence(s);
    if (e.checks.isEmpty() && e.cases.isEmpty() && e.reviews.isEmpty())
      return lines;
    List<String> passed = new List<String>(), other = new List<String>();
    for (Map<String, String> op : e.checks) {
      String item =
        op.get('source') +
        ' · ' +
        op.get('name') +
        ' · ' +
        op.get('status');
      if (op.get('status') == 'passed')
        passed.add('- ' + item);
      else
        other.add('- ' + item);
    }
    lines.add(
      '## Validation results\nRun by AgentOps in isolated GitHub Actions jobs before approval.\n' +
      (passed.isEmpty() ? 'None passed.' : String.join(passed, '\n'))
    );
    if (!e.cases.isEmpty()) {
      List<String> cases = new List<String>();
      for (Map<String, String> t : e.cases)
        cases.add(
          '- ' +
            t.get('criterion') +
            ' (' +
            t.get('id') +
            ') · ' +
            t.get('status')
        );
      lines.add('## Independent QA by criterion\n' + String.join(cases, '\n'));
    }
    if (!e.reviews.isEmpty()) {
      List<String> reviews = new List<String>();
      for (AIFeedback.Review r : e.reviews) {
        Integer blocking = 0;
        for (AIFeedback.Item f : r.findings)
          if (f.blocking)
            blocking++;
        reviews.add(
          '- ' +
            r.recommendation +
            ' · ' +
            blocking +
            ' blocking · ' +
            (r.findings.size() - blocking) +
            ' other findings'
        );
      }
      lines.add('## Code review outcome\n' + String.join(reviews, '\n'));
    }
    List<String> gaps = new List<String>{
      '- No checks ran on this pull request branch.'
    };
    gaps.addAll(other);
    for (String text : e.limitations)
      gaps.add(
        '- ' +
        (text.startsWith('Not executed: ') ? text : AIGitPull.clean(text, 400))
      );
    lines.add('## Not executed and limitations\n' + String.join(gaps, '\n'));
    return lines;
  }
  public static String identityText(AIGitPublication.State s) {
    List<String> lines = new List<String>{
      '## Implementation identity',
      '- Workflow ' +
      s.workflow +
      ' · implementation ' +
      s.attempt,
      '- Change set ' +
      s.version +
      ' · SHA-256 ' +
      s.digest,
      '- Base commit ' + s.snap.commitSha
    };
    if (s.verifiedPatch != null)
      lines.add(
        '- Applied implementation ' +
          s.verifiedPatch +
          ' · SHA-256 ' +
          s.patchHash
      );
    if (s.tree != null)
      lines.add('- Commit ' + s.revision + ' · tree ' + s.tree);
    lines.add('- Approval identity ' + s.identity);
    return String.join(lines, '\n');
  }

  public class Outcome {
    public String schemaVersion = '1',
      status,
      workflow,
      identity,
      repository,
      repositoryId,
      targetBranch,
      publicationBranch,
      baseCommit,
      changeSetHash,
      implementationHash,
      expectedTree,
      commitSha,
      treeSha,
      pullUrl,
      pullStatus,
      errorCode,
      error;
    public Id runId,
      requirementId,
      approvalId,
      approvedBy,
      changeSetVersion,
      implementationVersion;
    public Integer pullNumber;
    // Publication never merges. A merge is only reported by a status refresh.
    public Boolean merged = false;
    public Datetime recorded = System.now();
    public String started;
    public List<String> integrity;
  }
  public static String result(
    AIGitPublication.State s,
    AIGitPull.Result pull,
    String code
  ) {
    Outcome o = new Outcome();
    o.status = code != null
      ? 'Failed'
      : pull != null
          ? 'Pull request open'
          : s.phase == 'Verified' ? 'Published' : 'In progress';
    o.runId = s.run;
    o.requirementId = s.requirement;
    o.approvalId = s.approval;
    o.approvedBy = s.reviewer;
    o.workflow = s.workflow;
    o.identity = s.identity;
    o.repository = s.snap.owner + '/' + s.snap.repo;
    o.repositoryId = s.repositoryId;
    o.targetBranch = (s.targetSnapshot ?? s.snap).branch;
    o.publicationBranch = s.branch;
    o.baseCommit = s.snap.commitSha;
    o.changeSetVersion = s.version;
    o.changeSetHash = s.digest;
    o.implementationVersion = s.verifiedPatch;
    o.implementationHash = s.patchHash;
    o.expectedTree = s.expectedTree;
    o.commitSha = s.revision;
    o.treeSha = s.tree;
    o.started = s.stamp;
    o.integrity = new List<String>(s.integrity ?? new List<String>());
    if (pull != null) {
      o.pullNumber = pull.prNumber;
      o.pullUrl = pull.url;
      o.pullStatus = pull.status;
      o.integrity.add('Pull request contains only the approved commit');
      o.integrity.add('Pull request files match the approved change set');
    }
    o.errorCode = code;
    o.error = code == null
      ? null
      : guidance.get(code) ?? 'Check GitHub and the run timeline.';
    return JSON.serialize(o);
  }
  public static Id save(Id run, String result) {
    return AIExecutionContext.saveVersion(
      run,
      result,
      'Publication result',
      'publication-result.json'
    );
  }
}
