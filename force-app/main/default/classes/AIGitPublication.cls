public with sharing class AIGitPublication implements Queueable, Database.AllowsCallouts, Finalizer {
  private Id approvalId;
  @TestVisible
  private AIGitPublication(Id key) {
    approvalId = key;
  }
  private static Boolean sending = false;
  public static Boolean authorized() {
    return sending;
  }
  private static Boolean saving = false;
  public static Boolean internalWrite() {
    return saving;
  }
  public class State {
    public Id publicationStep,
      approval,
      run,
      requirement,
      source,
      version,
      reviewer,
      job;
    public String digest,
      branch,
      phase = 'Validated',
      tree,
      revision,
      url,
      error,
      repositoryId,
      stamp;
    public String workflowNotice;
    public Id verifiedPatch, validationReport;
    public Id qaReport;
    public String qaHash;
    // Feedback runs. Reviewed File versions and the approved upstream lineage.
    public Map<String, String> reviews;
    public String basis;
    // Final approval identity. Older approvals have none of these values.
    public String identity,
      producer,
      workflow,
      workflowHash,
      expectedTree,
      requirementText,
      design;
    public Integer attempt;
    public List<AIPublicationGate.Gate> gates;
    public List<String> revisions, integrity;
    // The branch was confirmed absent before this publication first created it.
    public Boolean reserved;
    public Id resultVersion;
    public String patchHash, validationHash;
    public AIToolLoop.Snapshot targetSnapshot;
    public Id previousApproval;
    public Integer correctionAttempt;
    public Integer pullNumber;
    public Boolean cancelled = false;
    public Integer retries = 0;
    public AIToolLoop.Snapshot snap;
  }
  private static void check(Boolean valid, String reason) {
    AIChangeSet.check(valid, reason);
  }
  public static String branch(Id requirement, Id run) {
    String value = 'agentops/' + requirement + '/' + run;
    check(
      Pattern.matches('agentops/[a-zA-Z0-9]{18}/[a-zA-Z0-9]{18}', value),
      'INVALID_BRANCH'
    );
    return value;
  }
  private static AI_Approval__c read(Id key, Boolean locked) {
    if (locked) {
      AI_Approval__c mutex = [
        SELECT Id
        FROM AI_Approval__c
        WHERE Id = :key
        WITH SYSTEM_MODE
        FOR UPDATE
      ];
    }
    return [
      SELECT
        Id,
        Run__r.CreatedById,
        Step_Run__r.Run__c,
        Step_Run__r.Status__c,
        Step_Run__r.Node_Type__c,
        Step_Run__r.Node_Key__c,
        Step_Run__r.Sequence__c,
        Status__c,
        Decision_By__c,
        Decision_At__c,
        Assigned_To__c,
        Run__c,
        Run__r.Status__c,
        Run__r.Requirement__c,
        Run__r.Requirement__r.Project__c,
        Run__r.Cancellation_Requested__c,
        Run__r.Workflow_Snapshot__c,
        Git_State__c
      FROM AI_Approval__c
      WHERE Id = :key
      WITH SYSTEM_MODE
    ];
  }
  private static State state(AI_Approval__c row) {
    check(row.Git_State__c != null, 'NO_CHANGE_SET');
    State s = (State) JSON.deserialize(row.Git_State__c, State.class);
    check(
      s.approval == row.Id &&
        s.run == row.Run__c &&
        s.requirement == row.Run__r.Requirement__c &&
        branch(s.requirement, s.run).equals(s.branch),
      'INVALID_BINDING'
    );
    return s;
  }
  @TestVisible
  private static void save(State s) {
    saving = true;
    try {
      update as system new AI_Approval__c(
        Id = s.approval,
        Git_State__c = JSON.serialize(s)
      );
    } finally {
      saving = false;
    }
  }
  @TestVisible
  private static AIChangeSet.Artifact artifact(State s) {
    List<ContentVersion> data = [
      SELECT VersionData
      FROM ContentVersion
      WHERE Id = :s.version AND IsLatest = TRUE
      WITH USER_MODE
    ];
    check(data.size() == 1, 'ARTIFACT_REPLACED');
    String raw = data[0].VersionData.toString();
    check(AIChangeSet.hash(raw).equals(s.digest), 'ARTIFACT_CHANGED');
    AIChangeSet.Artifact a = (AIChangeSet.Artifact) JSON.deserializeStrict(
      raw,
      AIChangeSet.Artifact.class
    );
    a.proposal.validate();
    if (s.gates != null)
      AIPublicationGate.verify(s);
    else if (s.verifiedPatch != null) {
      AIDebugCycle.read(s.verifiedPatch, s.patchHash);
      AICiGate.Report proof = (AICiGate.Report) JSON.deserialize(
        AIDebugCycle.read(s.validationReport, s.validationHash),
        AICiGate.Report.class
      );
      check(
        proof.phase == 'COMPLETED' &&
          proof.runId == s.run &&
          proof.artifactVersion == s.version &&
          proof.sourceStep == s.source &&
          proof.sourceHash == s.digest &&
          proof.plan.versionId == s.verifiedPatch &&
          proof.execution.validation.implementationHash == s.patchHash &&
          proof.plan.baseCommit == s.snap.commitSha,
        'STALE_VALIDATION'
      );
    }
    if (s.qaReport != null)
      AIQualityGate.verifyApproval(s);
    if (s.reviews != null)
      AIFeedback.verifyApproval(s);
    if (s.previousApproval != null || a.correction != null)
      check(
        s.previousApproval != null &&
          a.correction?.approval == s.previousApproval &&
          a.correction.ordinal == s.correctionAttempt &&
          a.correction.parent == s.snap.commitSha &&
          s.branch.equals(a.featureBranch) &&
          s.branch.equals(s.snap.branch) &&
          s.targetSnapshot != null,
        'INVALID_CORRECTION'
      );
    check(
      a.evidence?.repositoryId != null &&
      (s.repositoryId == null ||
      a.evidence.repositoryId == s.repositoryId),
      'REPOSITORY_MISMATCH'
    );
    return a;
  }
  public static void bind(
    Id key,
    AIExecutionContext c,
    AIExecutionContext.NodeOutput source
  ) {
    check(
      AIRunService.activeToolCheckpoint(c) &&
      read(key, true).Git_State__c == null,
      'INVALID_GATE'
    );
    State s = new State();
    s.approval = key;
    s.run = c.runId;
    s.requirement = c.requirement.Id;
    s.source = source.stepId;
    s.version = source.versionId;
    s.digest = source.proposalHash;
    s.snap = c.repository;
    s.branch = branch(s.requirement, s.run);
    for (AIWorkflowDefinition.Node pub : c.workflow.nodes) {
      if (
        pub.type != 'publishChanges' ||
        pub.config.get('sourceNodeId') != c.currentNode
      )
        continue;
      s.workflowNotice = 'Approval authorizes this workflow to publish the reviewed changes to GitHub.';
      for (AIWorkflowDefinition.Node pr : c.workflow.nodes)
        if (
          pr.type == 'createPullRequest' &&
          pr.config.get('sourceNodeId') == pub.id
        )
          s.workflowNotice +=
            ' It may open a ' +
            (pr.config.get('draft') == false ? 'ready-for-review' : 'draft') +
            ' pull request with requirement and agent summaries.';
    }
    if (
      c.ciPolicy != null &&
      s.workflowNotice != null &&
      !AIWorkspaceInspection.PATH.equals(c.ciPolicy.path)
    ) {
      AICiGate.policy(c);
      s.workflowNotice +=
        ' Automated tests: ' +
        c.ciPolicy.name +
        ' (' +
        c.ciPolicy.mode +
        '). ' +
        (c.ciPolicy.mode == 'DISPATCH_WORKFLOW'
          ? 'Approval authorizes a live GitHub Actions dispatch on this feature branch.'
          : 'AgentOps will only monitor existing CI.');
    }
    if (c.fix != null && c.currentNode == c.fix.gate) {
      AIRemediation.Cycle h = c.fix.latest();
      s.workflowNotice =
        s.workflowNotice.substringBefore(' It may open') +
        ' Existing PR only. Automated tests: ' +
        c.ciPolicy.name +
        ' (' +
        c.ciPolicy.mode +
        '). ' +
        (c.ciPolicy.mode == 'DISPATCH_WORKFLOW'
          ? 'Approval authorizes live dispatch.'
          : '');
      s.targetSnapshot = c.fix.target;
      s.previousApproval = h.approval;
      s.correctionAttempt = h.ordinal;
      s.pullNumber = c.fix.pull.prNumber;
      check(
        h.analysisVersion != null &&
          s.workflowNotice != null &&
          s.snap.commitSha == h.parent &&
          s.branch.equals(c.fix.pull.branch),
        'CORRECTION_BINDING'
      );
      for (String reviewer : c.fix.reviewers)
        check(
          c.outputs.get(reviewer)?.reviewed?.get(c.fix.producer) == s.version,
          'STALE_REVIEW'
        );
      s.workflowNotice =
        'Correction ' +
        h.ordinal +
        ' for ' +
        h.classification +
        ' failure. Append to ' +
        s.branch +
        ' at ' +
        h.parent +
        ' on existing PR ' +
        c.fix.pull.url +
        '. Review failed report ' +
        h.failedVersion +
        ', analysis ' +
        h.analysisVersion +
        ' and review Files. Reject any design or test weakening. ' +
        s.workflowNotice;
    }
    if (c.debugging != null) {
      AIDebugCycle.Attempt a = c.debugging.latest();
      check(
        c.debugging.verifiedVersion != null &&
          a.patchId == c.debugging.verifiedVersion &&
          a.sourceId == s.version &&
          a.sourceHash == s.digest,
        'STALE_VALIDATION'
      );
      s.verifiedPatch = a.patchId;
      s.patchHash = a.patchHash;
      s.validationReport = a.reportId;
      s.validationHash = a.reportHash;
    }
    if (c.qa != null) {
      check(c.qa.outcome == 'Passed' && c.qa.reportId != null, 'QA_REQUIRED');
      s.qaReport = c.qa.reportId;
      s.qaHash = c.qa.reportHash;
    }
    if (c.feedback != null) {
      AIFeedback.assertCurrent(c);
      s.reviews = AIFeedback.reviews(c);
      s.basis = AIFeedback.basis(c, c.currentNode);
    }
    s.repositoryId = artifact(s).evidence.repositoryId;
    AIPublicationGate.bind(c, c.currentNode, s);
    artifact(s);
    save(s);
  }
  // A blank identity matches only approvals opened before identities existed.
  public static void displayed(Id key, String identity) {
    AI_Approval__c row = read(key, false);
    if (row.Git_State__c != null)
      check(
        state(row).identity == (String.isBlank(identity) ? null : identity),
        'REVIEW_REFRESH_REQUIRED'
      );
  }
  // Runs under the decision locks with the live execution context.
  public static void confirm(Id key, AIExecutionContext c) {
    AI_Approval__c row = read(key, false);
    if (row.Git_State__c == null)
      return;
    State s = state(row);
    check(s.phase == 'Approved', 'INVALID_APPROVAL');
    if (s.gates == null) {
      // Opened by an earlier release. Record today's evidence before accepting.
      AIPublicationGate.bind(c, c.currentNode, s);
      artifact(s);
      save(s);
    }
    AIPublicationGate.current(c, c.currentNode, s);
    AIPublicationGate.ready(s);
  }
  public static void seal(Id key) {
    check(AIApprovalService.decidingApproval(key), 'HUMAN_DECISION_REQUIRED');
    AI_Approval__c row = read(key, false);
    if (row.Git_State__c == null)
      return;
    State s = state(row);
    check(s.reviewer == null && s.phase == 'Validated', 'ALREADY_SEALED');
    check(
      row.Status__c == 'Pending' &&
        row.Assigned_To__c == UserInfo.getUserId() &&
        AIToolLoop.current(s.snap),
      'INVALID_APPROVAL'
    );
    artifact(s);
    s.reviewer = UserInfo.getUserId();
    s.phase = 'Approved';
    save(s);
  }
  private static void permission(
    AI_Approval__c row,
    State s,
    String requiredStatus
  ) {
    check(
      row.Status__c == 'Approved' &&
        row.Step_Run__r.Run__c == s.run &&
        row.Step_Run__r.Node_Type__c == 'approval' &&
        row.Step_Run__r.Status__c == 'Completed' &&
        (requiredStatus == 'Completed' ||
        row.Run__r.CreatedById == s.reviewer) &&
        row.Decision_At__c != null &&
        s.reviewer == UserInfo.getUserId() &&
        row.Decision_By__c == s.reviewer &&
        row.Assigned_To__c == s.reviewer,
      'ASSIGNED_APPROVER_REQUIRED'
    );
    check(
      row.Run__r.Status__c == requiredStatus &&
        !row.Run__r.Cancellation_Requested__c &&
        !s.cancelled,
      'COMPLETED_RUN_REQUIRED'
    );
    check(
      row.Run__r.Requirement__r.Project__c == s.snap.projectId &&
        AIToolLoop.current(s.snap) &&
        AIProjectGitHubService.editable(s.snap.projectId),
      'PROJECT_CHANGED_OR_DENIED'
    );
    check(
      [
        SELECT COUNT()
        FROM AI_Approval__c
        WHERE
          Run__c = :s.run
          AND Id != :s.approval
          AND Step_Run__r.Sequence__c > :row.Step_Run__r.Sequence__c
        WITH SYSTEM_MODE
      ] == 0,
      'SUPERSEDED_GATE'
    );
    AIPublicationGate.publishable(
      s,
      AIWorkflowParser.parse(row.Run__r.Workflow_Snapshot__c),
      row.Step_Run__r.Node_Key__c
    );
  }
  public static String review(Id key) {
    AI_Approval__c row = read(key, false);
    if (row.Git_State__c == null)
      return null;
    State s = state(row);
    Map<String, Object> data = new Map<String, Object>{ 'state' => s };
    if (AIPublicationGate.guidance.containsKey(s.error))
      data.put('problem', AIPublicationGate.guidance.get(s.error));
    try {
      AIChangeSet.Artifact a = artifact(s);
      data.put('artifact', a);
      AIPublicationGate.Evidence evidence = AIPublicationGate.evidence(s);
      data.put('evidence', evidence);
      try {
        AIPublicationGate.ready(s);
        evidence.ready = s.gates != null;
      } catch (AIChangeSet.InvalidException e) {
        evidence.ready = false;
        evidence.problem = e.getMessage();
        data.put('problem', AIPublicationGate.explain(e.getMessage()));
      }
      if (a.correction != null) {
        String raw = AIRemediation.file(a.correction.failedVersion);
        check(
          AIChangeSet.hash(raw) == a.correction.failureHash,
          'REPORT_CHANGED'
        );
        AICiGate.Report report = (AICiGate.Report) JSON.deserialize(
          raw,
          AICiGate.Report.class
        );
        data.put('failedChecks', String.join(report.failures, ' | '));
        data.put(
          'analysis',
          AIRemediation.file(a.correction.analysisVersion).left(12000)
        );
      }
    } catch (AIChangeSet.InvalidException e) {
      data.put('problem', AIPublicationGate.explain(e.getMessage()));
    } catch (Exception e) {
      data.put(
        'problem',
        'Artifact unavailable or replaced. Request a new proposal.'
      );
    }
    return JSON.serialize(data);
  }
  private static void enqueue(State s) {
    AIGitPublication worker = new AIGitPublication(s.approval);
    if (System.isQueueable())
      s.job = System.enqueueJob(worker);
    else {
      AsyncOptions options = new AsyncOptions();
      options.MaximumQueueableStackDepth = 8;
      s.job = System.enqueueJob(worker, options);
    }
  }
  public static void start(Id key, Boolean cancel) {
    AI_Approval__c row = read(key, true);
    State s = state(row);
    check(
      s.reviewer == UserInfo.getUserId() &&
        s.workflowNotice == null &&
        !s.cancelled &&
        s.phase != 'Verified',
      'PUBLICATION_CLOSED'
    );
    if (cancel) {
      s.cancelled = true;
      s.error = 'Stopped. Inspect GitHub for any in-flight update.';
      save(s);
      return;
    }
    permission(row, s, 'Completed');
    artifact(s);
    if (s.job != null) {
      AsyncApexJob job = [
        SELECT Status
        FROM AsyncApexJob
        WHERE Id = :s.job
        WITH SYSTEM_MODE
      ];
      check(
        new Set<String>{ 'Failed', 'Aborted', 'Completed' }
          .contains(job.Status),
        'JOB_ACTIVE'
      );
    }
    if (s.phase == 'Approved') {
      s.phase = 'Preflight';
      s.stamp = System.now().formatGMT('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'');
    } else {
      s.retries++;
      check(s.retries <= 3, 'RETRY_LIMIT');
    }
    s.error = null;
    enqueue(s);
    save(s);
  }
  public static void authorizeRetry(
    AIExecutionContext c,
    AIWorkflowDefinition.Node action
  ) {
    String pub = (String) action.config.get('sourceNodeId');
    AIExecutionContext.NodeOutput result = c.outputs.get(pub);
    check(
      result?.outcome == 'success' && result.versionId != null,
      'PUBLICATION_REQUIRED'
    );
    State receipt = (State) JSON.deserialize(c.getOutput(pub), State.class);
    AI_Approval__c row = read(receipt.approval, true);
    State signed = state(row);
    permission(row, signed, 'Failed');
    check(
      signed.run == c.runId &&
        signed.phase == 'Verified' &&
        signed.publicationStep == result.stepId &&
        signed.revision == receipt.revision &&
        signed.version == receipt.version &&
        signed.digest.equals(receipt.digest),
      'STALE_PUBLICATION'
    );
    artifact(signed);
  }
  public static void beforePull(AIExecutionContext c, State expected) {
    AIGitAction.current(c);
    AI_Approval__c row = read(expected.approval, false);
    State latest = state(row);
    permission(row, latest, 'In Progress');
    check(
      latest.phase == 'Verified' &&
        latest.run == c.runId &&
        latest.version == expected.version &&
        latest.revision == expected.revision,
      'STALE_PUBLICATION'
    );
    artifact(latest);
  }
  public static void refreshable(AIGitPull.Result r) {
    State s = state(read(r.approval, false));
    check(
      s.run == r.run &&
        s.revision == r.revision &&
        s.phase == 'Verified' &&
        s.snap.owner == r.owner &&
        s.snap.repo == r.repo &&
        AIToolLoop.current(s.snap) &&
        AIProjectGitHubService.editable(s.snap.projectId),
      'PROJECT_CHANGED_OR_DENIED'
    );
  }
  private AIExecutionContext execution;
  public static void checkpoint(AIExecutionContext c, State s) {
    check(
      AIRunService.activeToolCheckpoint(c) && c.runId == s.run,
      'INVALID_CHECKPOINT'
    );
    State prior = state(read(s.approval, true));
    check(
      !prior.cancelled &&
        prior.version == s.version &&
        prior.phase != 'Verified',
      'STALE_PUBLICATION'
    );
    save(s);
  }
  public static void verifyCI(AICiGate.Report r) {
    AI_Approval__c row = read(r.approval, false);
    State s = state(row);
    check(
      s.phase == 'Verified' &&
        s.run == r.runId &&
        s.revision == r.published &&
        s.publicationStep == r.publicationStep &&
        s.repositoryId == r.repositoryId &&
        s.branch.equals(r.branch) &&
        row.Run__r.Requirement__r.Project__c == s.snap.projectId &&
        AIToolLoop.current(s.snap) &&
        AIProjectGitHubService.editable(s.snap.projectId),
      'CI_PUBLICATION_CHANGED'
    );
    AIGitPublication worker = new AIGitPublication(r.approval);
    worker.work = s;
    worker.base();
    check(worker.head() == s.revision, 'CI_BRANCH_CHANGED');
  }
  public static AINodeResult action(
    AIExecutionContext c,
    Id key,
    AIWorkflowDefinition.Node pub,
    Boolean pr
  ) {
    AIGitAction.current(c);
    AI_Approval__c row = read(key, false);
    State s = state(row);
    attempted = s;
    permission(row, s, 'In Progress');
    AICiGate.policy(c);
    String gate = (String) pub.config.get('sourceNodeId');
    AIExecutionContext.NodeOutput dev = c.outputs.get(
      (String) c.workflow.getNode(gate).config.get('changeSetSourceNodeId')
    );
    check(
      s.run == c.runId &&
        s.snap.projectId == c.repository.projectId &&
        s.snap.commitSha == c.repository.commitSha &&
        s.snap.treeSha == c.repository.treeSha &&
        s.snap.branch.equals(c.repository.branch) &&
        s.requirement == c.requirement.Id &&
        s.source == dev?.stepId &&
        s.version == dev.versionId &&
        s.digest.equals(dev.proposalHash) &&
        row.Step_Run__r.Node_Key__c.equals(gate) &&
        s.job == null,
      'APPROVAL_MISMATCH'
    );
    check(
      (c.fix == null) == (s.previousApproval == null),
      'CORRECTION_REQUIRED'
    );
    if (c.fix != null) {
      State prior = state(read(s.previousApproval, false));
      check(
        prior.run == s.run &&
          prior.phase == 'Verified' &&
          prior.revision == s.snap.commitSha &&
          prior.tree == s.snap.treeSha &&
          prior.repositoryId == s.repositoryId &&
          prior.branch.equals(s.branch) &&
          c.fix.pull.prNumber == s.pullNumber &&
          c.fix.latest().approval == prior.approval &&
          c.fix.latest().ordinal == s.correctionAttempt &&
          prior.publicationStep == c.fix.pull.publicationStep &&
          prior.approval == c.fix.pull.approval,
        'STALE_CORRECTION'
      );
    }
    if (s.gates != null)
      AIPublicationGate.current(c, gate, s);
    AIChangeSet proposal = artifact(s).proposal;
    AIGitPublication worker = new AIGitPublication(key);
    worker.execution = c;
    worker.work = s;
    AINodeResult r = new AINodeResult('success');
    if (pr) {
      AIExecutionContext.NodeOutput out = c.outputs.get(pub.id);
      check(
        s.phase == 'Verified' &&
          out?.stepId != null &&
          out.stepId == s.publicationStep &&
          out.versionId != null &&
          [
            SELECT COUNT()
            FROM AI_Step_Run__c
            WHERE
              Id = :out.stepId
              AND Run__c = :s.run
              AND Node_Key__c = :pub.id
              AND Status__c = 'Completed'
            WITH USER_MODE
          ] == 1,
        'PUBLICATION_REQUIRED'
      );
      List<ContentVersion> files = [
        SELECT VersionData
        FROM ContentVersion
        WHERE Id = :out.versionId AND IsLatest = TRUE
        WITH USER_MODE
      ];
      check(
        files.size() == 1 &&
        AIChangeSet.hash(files[0].VersionData.toString())
          .equals(out.proposalHash),
        'PUBLICATION_REPLACED'
      );
      State published = (State) JSON.deserialize(
        files[0].VersionData.toString(),
        State.class
      );
      check(
        published.phase == 'Verified' &&
          published.approval == key &&
          published.publicationStep == out.stepId &&
          published.source == s.source &&
          published.version == s.version &&
          published.digest.equals(s.digest) &&
          published.run == s.run &&
          published.repositoryId == s.repositoryId &&
          published.branch.equals(s.branch) &&
          published.revision == s.revision &&
          published.tree == s.tree &&
          published.snap.commitSha == s.snap.commitSha &&
          published.snap.branch.equals(s.snap.branch),
        'PUBLICATION_MISMATCH'
      );
      if (c.workflow.getNode(c.currentNode).type == 'runAutomatedTests') {
        return AICiGate.execute(c, s);
      }
      if (c.fix != null) {
        worker.base();
        check(worker.head() == s.revision, 'UNEXPECTED_BRANCH_HEAD');
        return AIGitPull.continuePull(c.fix.pull, s);
      }
      if (c.pullNonce == null) {
        c.pullNonce = EncodingUtil.convertToHex(Crypto.generateAesKey(128));
        r.checkpoint = true;
        return r;
      }
      worker.base();
      s.phase = 'Verify';
      worker.advance(proposal);
      return AIGitPull.process(
        c,
        s,
        proposal,
        row.Decision_At__c,
        dev.revisionNumber
      );
    }
    if (s.phase == 'Approved') {
      s.phase = c.fix == null ? 'Preflight' : 'Build';
      s.stamp = System.now().formatGMT('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'');
      s.publicationStep = c.claim.Id;
    }
    // The same approved publication goes on after a person continued the run. Its
    // saved phase prevents that anything is created twice.
    if (
      s.publicationStep != null &&
      c.metadata.get('continuedStep') == String.valueOf(s.publicationStep)
    )
      s.publicationStep = c.claim.Id;
    check(
      s.publicationStep == c.claim.Id && s.phase != 'Verified',
      'STALE_PUBLICATION'
    );
    if (c.fix != null) {
      worker.base();
      String actual = worker.head();
      check(
        actual == s.snap.commitSha ||
        (s.revision != null &&
        actual == s.revision),
        'UNEXPECTED_BRANCH_HEAD'
      );
      AIGitPull.verifyExisting(c.fix.pull, actual);
    }
    worker.advance(proposal);
    c.externalReceipt =
      'Feature branch ' +
      s.branch +
      ' | ' +
      (s.revision == null
        ? (s.phase == 'Branch' ? 'Ready to create' : 'Branch created')
        : (s.phase == 'Publish'
            ? 'Commit created '
            : s.phase == 'Verify' ? 'Reference updated ' : 'Verified ') +
          s.revision);
    r.publication = s;
    r.checkpoint = s.phase != 'Verified';
    if (!r.checkpoint) {
      r.output.text = JSON.serialize(s);
      r.output.proposalHash = AIChangeSet.hash(r.output.text);
      r.publicationResult = AIPublicationGate.result(s, null, null);
    }
    return r;
  }
  // The approval being handled, so a failure can still report what it concerned.
  public static State attempted { get; private set; }
  private State work;
  private Map<String, Object> api(String verb, String resource, Object body) {
    List<String> parts = new List<String>{
      'repos',
      work.snap.owner,
      work.snap.repo
    };
    parts.addAll(resource.split('/'));
    AIGitHubClient.Response r = new AIGitHubClient.Response();
    if (verb != 'GET') {
      if (execution != null)
        AIGitAction.current(execution);
      AI_Approval__c fresh = read(work.approval, false);
      State latest = state(fresh);
      permission(
        fresh,
        latest,
        execution != null ? 'In Progress' : 'Completed'
      );
      check(
        latest.job == work.job &&
          !latest.cancelled &&
          fresh.Status__c == 'Approved' &&
          fresh.Run__r.Requirement__r.Project__c == work.snap.projectId &&
          AIToolLoop.current(work.snap) &&
          !fresh.Run__r.Cancellation_Requested__c,
        'STOPPED'
      );
      check(
        [
          SELECT COUNT()
          FROM ContentVersion
          WHERE Id = :work.version AND IsLatest = TRUE
          WITH USER_MODE
        ] == 1,
        'ARTIFACT_REPLACED'
      );
    }
    sending = true;
    Map<String, Object> result;
    try {
      result = (Map<String, Object>) AIGitHubClient.git(parts, verb, body, r);
    } finally {
      sending = false;
    }
    if (r.statusCode == 404 && resource.startsWith('git/ref/'))
      return null;
    check(r.error == null, r.error?.code);
    return result;
  }
  private String head() {
    Map<String, Object> ref = api('GET', 'git/ref/heads/' + work.branch, null);
    if (ref == null)
      return null;
    check(
      ('refs/heads/' + work.branch).equals((String) ref.get('ref')),
      'REF_MISMATCH'
    );
    return objectSha(ref.get('object'));
  }
  private String objectSha(Object item) {
    return AIChangeSet.sha((String) ((Map<String, Object>) item).get('sha'));
  }
  private void base() {
    AIToolLoop.Snapshot snap = work.targetSnapshot ?? work.snap;
    AIGitHubService.Repository repo = AIChangeSet.repository(snap);
    check(
      work.repositoryId == String.valueOf(repo.id) &&
        work.branch != snap.branch &&
        work.branch != repo.default_branch,
      'PROTECTED_OR_CHANGED_REPOSITORY'
    );
    AIGitHubService.Result r = AIGitHubService.getBranch(
      snap.owner,
      snap.repo,
      snap.branch
    );
    check(r.error == null, r.error?.code);
    check(
      snap.commitSha.equals(r.branch.head.sha) &&
      snap.treeSha.equals(r.branch.head.head?.tree?.sha),
      'BASE_ADVANCED_REFRESH_PROPOSAL'
    );
  }
  private void verifyCommit() {
    Map<String, Object> data = api('GET', 'git/commits/' + work.revision, null);
    List<Object> parents = (List<Object>) data.get('parents');
    check(
      objectSha(data) == work.revision &&
        objectSha(data.get('tree')) == work.tree &&
        (work.expectedTree == null ||
        work.tree == work.expectedTree) &&
        parents.size() == 1 &&
        objectSha(parents[0]) == work.snap.commitSha,
      'COMMIT_MISMATCH'
    );
  }
  private void advance(AIChangeSet proposal) {
    String parent = work.snap.commitSha;
    String current = head();
    if (work.phase == 'Publish' && current != null && current == work.revision)
      work.phase = 'Verify';
    if (work.phase == 'Verify') {
      check(
        work.repositoryId ==
        String.valueOf(AIChangeSet.repository(work.snap).id),
        'REPOSITORY_CHANGED'
      );
      check(current == work.revision, 'REF_MISMATCH');
      verifyCommit();
      Map<String, Object> diff = api(
        'GET',
        'compare/' + parent + '...' + work.revision,
        null
      );
      List<Object> files = (List<Object>) diff.get('files');
      check(String.valueOf(diff.get('ahead_by')) == '1', 'COMPARE_MISMATCH');
      AIPublicationGate.match(files, proposal, 'COMPARE_MISMATCH');
      work.integrity = new List<String>{
        'Approval and evidence hashes verified',
        'One commit on the approved base',
        'Published file contents match the approved change set'
      };
      if (work.expectedTree != null)
        work.integrity.add(
          'Published tree equals the tree that Developer validation and QA tested'
        );
      work.phase = 'Verified';
      return;
    }
    base();
    if (work.phase == 'Preflight') {
      // Saved before the first write, so a lost response can be reconciled.
      check(current == null, 'BRANCH_EXISTS_START_NEW_RUN');
      work.reserved = true;
      work.phase = 'Branch';
      return;
    }
    if (work.phase == 'Branch') {
      check(work.previousApproval == null, 'CORRECTION_BRANCH_FORBIDDEN');
      if (work.reserved == true && current == parent) {
        work.phase = 'Build';
        return;
      }
      check(current == null, 'BRANCH_EXISTS_START_NEW_RUN');
      Map<String, Object> ref = api(
        'POST',
        'git/refs',
        new Map<String, Object>{
          'ref' => 'refs/heads/' + work.branch,
          'sha' => parent
        }
      );
      check(
        objectSha(ref.get('object')) == parent &&
        ('refs/heads/' + work.branch).equals((String) ref.get('ref')),
        'REF_MISMATCH'
      );
      work.phase = 'Build';
      return;
    }
    check(current == parent, 'UNEXPECTED_BRANCH_HEAD');
    if (work.phase == 'Build') {
      // Content-addressed blobs and tree can be rebuilt from the approved version.
      // Both commit identities and their timestamp are fixed across attempts.
      List<Object> entries = new List<Object>();
      for (AIChangeSet.Change f : proposal.files) {
        String blobId;
        if (f.operation != 'DELETE') {
          blobId = objectSha(
            api(
              'POST',
              'git/blobs',
              new Map<String, Object>{
                'encoding' => 'base64',
                'content' => EncodingUtil.base64Encode(Blob.valueOf(f.content))
              }
            )
          );
          check(
            blobId == AIPublicationGate.blobSha(f.content),
            'CONTENT_MISMATCH'
          );
        }
        entries.add(
          new Map<String, Object>{
            'mode' => '100644',
            'type' => 'blob',
            'path' => f.path,
            'sha' => blobId
          }
        );
      }
      work.tree = objectSha(
        api(
          'POST',
          'git/trees',
          new Map<String, Object>{
            'base_tree' => work.snap.treeSha,
            'tree' => entries
          }
        )
      );
      check(work.tree != work.snap.treeSha, 'EMPTY_COMMIT');
      // Compare with the validated tree before any commit or branch update.
      check(
        work.expectedTree == null || work.tree == work.expectedTree,
        'CONTENT_MISMATCH'
      );
      Map<String, String> actor = new Map<String, String>{
        'name' => 'AgentOps',
        'email' => 'agentops@users.noreply.github.com',
        'date' => work.stamp
      };
      work.revision = objectSha(
        api(
          'POST',
          'git/commits',
          new Map<String, Object>{
            'message' => proposal.commitMessage,
            'tree' => work.tree,
            'parents' => new List<String>{ parent },
            'author' => actor,
            'committer' => actor
          }
        )
      );
      work.url =
        'https://github.com/' +
        work.snap.owner +
        '/' +
        work.snap.repo +
        '/commit/' +
        work.revision;
      work.phase = 'Publish';
      return;
    }
    check(work.phase == 'Publish', 'INVALID_PHASE');
    verifyCommit();
    if (work.previousApproval != null)
      AIGitPull.verifyExisting(execution.fix.pull, parent);
    check(head() == parent, 'UNEXPECTED_BRANCH_HEAD');
    api(
      'PATCH',
      'git/refs/heads/' + work.branch,
      new Map<String, Object>{ 'sha' => work.revision, 'force' => false }
    );
    work.phase = 'Verify';
  }
  public void execute(QueueableContext context) {
    System.attachFinalizer(new AIGitPublication(approvalId));
    runJob(context.getJobId());
  }
  public void execute(FinalizerContext context) {
    if (context.getResult() == ParentJobResult.SUCCESS)
      return;
    State interrupted = state(read(approvalId, true));
    if (interrupted.job != context.getAsyncApexJobId() || interrupted.cancelled)
      return;
    interrupted.job = null;
    interrupted.error = 'Job interrupted. Inspect the feature branch before retrying.';
    save(interrupted);
  }
  @TestVisible
  private void runJob(Id jobId) {
    AI_Approval__c row = read(approvalId, false);
    work = state(row);
    if (
      jobId == null ||
      work.job != jobId ||
      work.cancelled ||
      work.phase == 'Verified'
    )
      return;
    try {
      permission(row, work, 'Completed');
      AIChangeSet.Artifact a = artifact(work);
      advance(a.proposal);
    } catch (AIChangeSet.InvalidException e) {
      work.error = e.getMessage();
    } catch (Exception e) {
      work.error = 'Publication failed. Check permissions and branch state.';
    }
    State fresh = state(read(approvalId, true));
    if (fresh.job != work.job)
      return;
    work.cancelled = fresh.cancelled;
    work.job = null;
    if (work.cancelled)
      work.error = 'Stopped. Last phase recorded. Check GitHub for any in-flight update.';
    else if (work.error == null && work.phase != 'Verified') {
      if (AIWorkflowDispatcher.canChain())
        enqueue(work);
      else
        work.error = 'Queue limit reached. Resume with Publish or retry.';
    }
    if (work.error != null || work.phase == 'Verified')
      work.resultVersion = AIPublicationGate.save(
        work.run,
        AIPublicationGate.result(work, null, work.error)
      );
    save(work);
  }
}
