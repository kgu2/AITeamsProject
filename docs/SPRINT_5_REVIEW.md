# Sprint 5 review and closeout

December 30, 2026 · Creative (`agentops-dev`, 00D4x000004zpcrEAA) · Step 5.10 · **READY FOR MANUAL ACCEPTANCE**

Sprint 5 is **not complete**. The core flow from requirement to draft pull request and passing CI has run live once. All automated tests pass, the five functional defects found in this step are fixed and deployed, and no Critical or High defect is open. Final Approval revision, rejection, remediation and browser acceptance have never been exercised live. The [manual test script](#manual-test-script) covers them.

Evidence labels used throughout:

| Label        | Meaning                                                                   |
| ------------ | ------------------------------------------------------------------------- |
| **Live**     | Observed in Creative records or through a read-only GitHub or OpenAI call |
| **Mocked**   | Passing Apex or Jest test with simulated GitHub, OpenAI and CI traffic    |
| **Reviewed** | Confirmed by reading the source only                                      |

## Capability inventory

All components below are deployed. Limits that apply to more than one step are under [Known limitations](#known-limitations).

| Step      | Capability                                                  | Main components                                                                               | Tests                                                       | Live evidence                                                         | Classification                                                 |
| --------- | ----------------------------------------------------------- | --------------------------------------------------------------------------------------------- | ----------------------------------------------------------- | --------------------------------------------------------------------- | -------------------------------------------------------------- |
| 5.1       | GitHub connection                                           | AIGitHubConnection, Named Credential AgentOps_GitHub                                          | AIGitHubConnectionTest                                      | Reads succeeded on December 30                                        | Implemented and verified                                       |
| 5.2       | GitHub read service                                         | AIGitHubService, AIGitHubClient                                                               | AIGitHubServiceTest                                         | Repository, branches and file reads succeeded                         | Implemented and verified                                       |
| 5.3       | Project configuration                                       | AI_Project__c, AIProjectGitHubService, AIProjectGitHubController, agentOpsProjectGitHubConfig | AIProjectGitHubTest, Jest                                   | Project is Connected to kgu2/agentops-sandbox                         | Implemented and verified                                       |
| 5.4       | Agent tools                                                 | AI_Tool__mdt (six records), AIToolRegistry, AIToolExecutor, AIGitHubToolHandler, agentBuilder | AIToolTest, Jest                                            | Architect and Developer tool reads                                    | Implemented and verified                                       |
| 5.5       | Tool calling and repository context                         | AIToolLoop, OpenAIProvider                                                                    | AIToolLoopTest                                              | RUN-000024, RUN-000026                                                | Implemented and verified                                       |
| 5.6–5.6.4 | Change sets, bound approval, publication, upstream revision | AIChangeSet, AIGitPublication, AIGitBinding, AIApprovalService, aiApprovalReview              | AIChangeSetTest, AIGitPublicationTest, AIRevisionTest, Jest | Publication live. Final Approval to Developer revision is mocked only | Implemented but not fully verified                             |
| 5.7       | Pull request creation and tracking                          | AIGitPull, AIGitAction                                                                        | AIGitPullTest, Jest                                         | Draft PR #1 open and unmerged                                         | Implemented and verified for creation. PR-only retry is mocked |
| 5.8       | Workflow safeguards                                         | AIWorkflowDispatcher, AIRunService, AIRecoveryService                                         | AIAsyncWorkflowTest, AIGitPullTest                          | Approval cancellation only                                            | Implemented but not fully verified                             |
| 5.9       | Automated test gate                                         | AICiGate, AICiApi, AICiConfig                                                                 | AICiTest, AICiMonitorTest, Jest                             | Monitoring a pull_request run. Dispatch and push modes are mocked     | Implemented but not fully verified                             |
| 5.9.1     | CI failure remediation                                      | AIRemediation                                                                                 | AIRemediationTest                                           | None                                                                  | Implemented but not fully verified                             |

Nothing in scope is missing or partially implemented. Automatic merging is deferred by architectural decision. No release blocker is known.

## Environment verification

Read-only checks after the final product deployment.

| Check                           | Result                                                                                                                                              |
| ------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| Seven objects and fields        | All describe successfully                                                                                                                           |
| Apex, triggers, LWC, tabs       | All 262 repository files compared before the change with no code difference. The changed product code and test files matched again after deployment |
| App and AgentOps_Access         | Deployed and assigned. Org copies differ only by defaults Salesforce adds                                                                           |
| GitHub through Named Credential | Reads succeeded. main is ac178d1d68f2c98f636dccd89fe643d1e0c628b6                                                                                   |
| OpenAI through Named Credential | gpt-6-luna replied (23 tokens)                                                                                                                      |
| Recovery job                    | 08eaj00001KJ1XRAA1 WAITING, hourly, next fire 06:00 UTC. The only live AgentOps schedule                                                            |
| Agents                          | Five active. Developer returns GitHub Change Set. Developer and Architect hold all six read tools                                                   |
| Workflow                        | SPRINT4_FULL_SDLC v5 published, active and unchanged. It is the only active workflow for new runs                                                   |
| Project testing policy          | Monitor existing CI, AgentOps CI, 30 minutes, 1 minute polling                                                                                      |
| Pending user data               | RUN-000020 still waits on archived v3. Left untouched                                                                                               |

## Test results

| Suite                            | Result                                                                                                                                         |
| -------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------- |
| Apex before changes              | 214 of 214 unique test methods passed, 92.1% coverage of repository classes                                                                    |
| Regression tests on unfixed code | 4 Apex tests and 2 Jest tests failed as expected, reproducing D-01 to D-05                                                                     |
| Apex after product fixes         | 215 of 215 passed, 7,688 of 8,345 lines (92.1%). Runs 707aj00001e97ix, 707aj00001e8bWI, 707aj00001e8yKl, 707aj00001e8d6m, 707aj00001e8HMU      |
| Added afterwards                 | AIRemediationTest.movedBranch. The class passed 8 of 8 on deployment. Current total is 216 methods. No product code changed after the full run |
| Jest                             | 98 of 98 passed in 10 suites                                                                                                                   |
| ESLint                           | No findings                                                                                                                                    |

Salesforce reports more result rows (237 for the final run) because it counts each `@TestSetup` execution. Lowest class coverage is AIRequirementController at 76%, AIEndNodeHandler at 78% and AIApprovalController at 82%.

## End-to-end results

### E2E-01 Successful feature development: passed live once

RUN-000026 on v5, requirement "TESTING 5.9", 13 steps, about 8 minutes, 22,337 tokens. The requirement asked for one documentation file, so this does not demonstrate a Salesforce feature being generated.

| Check                               | Evidence                                                                                                                    |
| ----------------------------------- | --------------------------------------------------------------------------------------------------------------------------- |
| Every configured stage ran in order | Step history from Business Analyst through completed                                                                        |
| Commit                              | fc451a14a309503c944f96744e7e3e5d1389ac43, one parent, main                                                                  |
| Only approved content               | PR #1 has one commit and one file, docs/agentops-ci-verification.md, matching the approved File digest                      |
| Target branch unchanged             | main equals the commit pinned at the start                                                                                  |
| PR not merged                       | [PR #1](https://github.com/kgu2/agentops-sandbox/pull/1) is an open draft                                                   |
| CI really ran                       | GitHub run 52684551945, attempt 1, pull_request event, tested SHA equals the published SHA, job "Automated Tests" succeeded |
| Test counts                         | None. The pipeline reports steps only, so AgentOps shows no count                                                           |

This run predates the D-01 prompt fix. Repeat it once as test T1.

### E2E-02 Revision loops: partly live

| Check                                                           | Evidence                                                            |
| --------------------------------------------------------------- | ------------------------------------------------------------------- |
| Design revision in the same run                                 | Live. RUN-000024 reran only the Architect and opened a new approval |
| Final Approval revision through Developer, QA and Code Reviewer | Mocked. AIGitPublicationTest.reviseDeveloperThroughReviewers        |
| Old approval and File cannot publish                            | Mocked. superseded, replaced                                        |
| Limits, retry and cancellation in a revision                    | Mocked. AIRevisionTest                                              |

### E2E-03 CI failure and remediation: mocked only

| Check                                                                                                | Evidence                                                                                                           |
| ---------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------ |
| Failure, analysis, correction, reviews, new approval, second commit, same PR, new CI run, completion | AIRemediationTest.corrected                                                                                        |
| Failed report stays available                                                                        | corrected                                                                                                          |
| Revision and rejection of a corrective approval                                                      | revision, reject                                                                                                   |
| Infrastructure, dependency and credential failures ineligible                                        | rules                                                                                                              |
| Attempt limit and repeated failure stop                                                              | rules                                                                                                              |
| External branch change blocks the corrective commit                                                  | movedBranch (new)                                                                                                  |
| Out-of-scope or test-weakening corrections                                                           | unsafeScope                                                                                                        |
| Creative configuration                                                                               | An in-memory copy of v5 with one correction validates at 53 steps and is rejected at 52 and 33. v5 was not changed |

### E2E-04 Rejection and cancellation: partly live

| Case                                   | Evidence                                                        |
| -------------------------------------- | --------------------------------------------------------------- |
| Reject at a standard approval          | Mocked. AIApprovalIntegrationTest.reject                        |
| Reject a change set before publication | Mocked. AIGitPublicationTest.pendingAndRejected                 |
| Reject at Corrective Approval          | Mocked. AIRemediationTest.reject                                |
| Cancel while an approval waits         | Live. RUN-000018 (Design), RUN-000019 (Final)                   |
| Cancel during an agent call            | Mocked. cancelDuringCall. The late result is discarded          |
| Cancel publication                     | Mocked. AIGitPublicationTest.cancelled                          |
| Cancel during PR creation              | Mocked. cancellationAfterPost. The created PR is still recorded |
| Cancel during CI monitoring            | Mocked. AICiTest.cancelled                                      |
| Cancel during remediation              | Mocked. AIRemediationTest.cancellation                          |

**Unavoidable races.** Salesforce and GitHub share no transaction. A request already sent when you cancel may still create a branch, commit, PR or CI run. OpenAI may still charge for a call in flight. Cancelling AgentOps never cancels GitHub Actions.

### E2E-05 Failure and recovery: mocked

| Scenario                           | Behavior                                                                            | Evidence                                                        |
| ---------------------------------- | ----------------------------------------------------------------------------------- | --------------------------------------------------------------- |
| Interrupted LLM call               | Fails as EXTERNAL_OUTCOME_UNKNOWN, never replayed                                   | stale, regexFailureDoesNotReplay. Seen live in RUN-000015       |
| Interrupted artifact save          | The transaction rolls back and is handled as an interrupted step                    | Reviewed, finalizerGuard                                        |
| Interrupted approval creation      | Created in the same transaction as the waiting step. Replay returns the same record | Reviewed. Replay tested by createReplayAndFiles                 |
| Branch created, commit fails       | The saved phase is resumed                                                          | AIGitPublication phases, publish. The exact pairing is Reviewed |
| Ambiguous reference update         | Compared with the expected commit, no second write                                  | timeout, reconcile                                              |
| Published, PR creation fails       | Retry the PR only                                                                   | retryOnlyPR                                                     |
| PR created, response lost          | Search for the PR, never create another                                             | uncertain, unrelated                                            |
| Ambiguous CI dispatch              | Search for the run, never send again                                                | ambiguousPost, emptyResponse, lostResponse                      |
| Interrupted monitoring             | Resume from the checkpoint                                                          | lostResponse                                                    |
| Interrupted corrective publication | Same phase recovery as the original publication                                     | Reviewed. Branch drift tested by movedBranch                    |
| Duplicate or stale Queueable       | Loses its claim and cannot commit                                                   | finalizerGuard, stale, AICiTest.complete                        |
| Transient errors and rate limits   | Bounded retry with delay                                                            | retrySuccess, retryExhaustion, transientRead, rate              |

### E2E-06 Security: no bypass found

| Area                           | Finding                                                                                                                                                                                                        |
| ------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Record access, CRUD and FLS    | Private objects, `with sharing` services and user-mode reads. AgentOps_Access has read-only approvals, no delete and no View or Modify All. Tests: denied, reviewerAccess, enforcesReadAccessAndPrivateSharing |
| Authorized actions             | Publishing a workflow or a testing policy needs Manage AI Workflows. Only the assigned reviewer decides. Only the initiating reviewer can authorize a GitHub write                                             |
| Approval binding               | Approval pins the File version, SHA-256, reviewer, project and branch. Changed or replaced versions fail. Tests: protectedBinding, replaced, superseded                                                        |
| Agents cannot approve or write | All six tools are read-only. Model text never sets routing, approvals or limits. Each Git write rechecks the human approval                                                                                    |
| Shared GitHub credential       | Not sufficient on its own. Write calls need an active Apex authorization flag, which is set only after approval, project and claim checks                                                                      |
| Endpoints and dispatch         | Built from allowlisted segments. Only the workflow pinned in the project policy can be dispatched                                                                                                              |
| Files                          | Credential paths, `.github` and binary types are blocked. Corrections cannot touch test, configuration or security paths                                                                                       |
| Untrusted content              | Repository text, feedback and CI names are marked untrusted and credential patterns are withheld. Raw CI logs are never read                                                                                   |

Prompt injection can still influence the wording of a proposal, and pattern checks can miss a weakened assertion. Human review of the diff is the control. Cross-user sharing is tested only in Apex because Creative has one AgentOps user. Branch protection on `main` was not checked. AgentOps never writes to `main`, but GitHub should enforce that separately.

### E2E-07 Backward compatibility: automated

| Capability                                                 | Evidence                                                                                                            |
| ---------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------- |
| AI Playground, standalone agents                           | AIPlaygroundControllerTest, AgentTestingControllerTest, AgentExecutionServiceTest. The provider call succeeded live |
| Workflows without a project, GitHub, PR, CI or remediation | AIOrchestrationTest, AIAsyncWorkflowTest, AIGitPullTest, AICiMonitorTest                                            |
| Immediate-predecessor revisions, approvals, recovery       | AIRevisionTest, AIApprovalIntegrationTest, AIAsyncWorkflowTest                                                      |
| Migration                                                  | None needed. Runs keep their snapshots and v5 is unchanged                                                          |

## Workflow Builder and workspace

Every item in the Sprint 5 checklist can be configured in the UI: agents, output format, tools, change-set source, revision target, publication source, PR options, testing mode, failure policy, analyst, eligible steps and correction limit. No JSON editing is needed. The validator rejects missing sources, wrong modes, out-of-range limits and paths that exceed Maximum steps. Published versions are read-only and runs use snapshots. This was checked by source review, Jest and Apex validation, not in a browser.

Run Monitoring and the approval review show every item on the visibility checklist. Commit history appears per publication step instead of as one list. D-04 and D-05 were the only usability defects found.

## Performance and platform limits

| Area             | Observation                                                                                                            |
| ---------------- | ---------------------------------------------------------------------------------------------------------------------- |
| Tokens           | RUN-000026 used 22,337 of a 500,000 budget                                                                             |
| Duration         | About 8 minutes including human approvals. The execution deadline is 2 hours and restarts at each approval             |
| Callouts and CPU | Each worker performs one bounded phase. A probe with several GitHub reads used 169 ms of CPU                           |
| GitHub quota     | 4,994 requests remained after the probe                                                                                |
| CI polling       | At most 32 polls and 30 minutes                                                                                        |
| Queueable chain  | Depth 1,000 for all workflows since Sprint 9. When exhausted, the hourly job resumes the run                           |
| Artifacts        | 5 files, 20 KB each, 50 KB in total. Larger outputs are stored as Files. Since Sprint 9 a monthly job removes old ones |
| Recovery         | 10 runs per hourly sweep                                                                                               |

Heap use and high-volume behavior were not measured live. No optimization was made because no limit problem was demonstrated.

## Defect register

| ID   | Severity | Capability          | Status          |
| ---- | -------- | ------------------- | --------------- |
| D-01 | Medium   | Agent prompts       | Fixed, deployed |
| D-02 | Medium   | Corrective revision | Fixed, deployed |
| D-03 | Medium   | CI gate             | Fixed, deployed |
| D-04 | Low      | Run Monitoring      | Fixed, deployed |
| D-05 | Low      | Error details       | Fixed, deployed |
| D-06 | Low      | Documentation       | Fixed           |

**D-01 Old requirement status leaked into agent prompts**

- Reproduce: let a run fail, then choose Start new attempt.
- Expected: agents see only the business request.
- Actual: QA and Code Reviewer in RUN-000026 discussed a `Failed` status left over from RUN-000025.
- Cause: the whole Salesforce record was serialized into the prompt.
- Resolution: send name, description, acceptance criteria, additional context and priority only. AIAgentNodeHandler.
- Regression test: AIOrchestrationTest.largeWorkflowPrompts.

**D-02 Harmless corrective revision failed the run**

- Reproduce: at a corrective approval, request a new commit message while keeping the file content.
- Expected: a replacement approval.
- Actual: the run failed with REPEATED_CORRECTION.
- Cause: the duplicate check compared the revision with its own cycle.
- Resolution: a human revision may keep its own cycle's content. Content from earlier cycles is still blocked. AIRemediation.
- Regression test: AIRemediationTest.revision.

**D-03 CI gate could fail after a corrective push**

- Reproduce: GitHub replaces the PR's test merge commit between two polls. Simulated, not seen live.
- Expected: monitoring continues while head and base are unchanged.
- Actual: the run failed with CI_MERGE_CHANGED and could not be retried.
- Cause: GitHub recomputes that commit asynchronously, so the first value can be stale.
- Resolution: require a current merge commit only when the CI result is for the merge commit itself. Head and base checks are unchanged. AICiGate.
- Regression test: AICiTest.mergeRefresh.

**D-04 Errors while opening a CI step without results**

- Reproduce: open the CI step before its first checkpoint, or after cancelling it.
- Expected: the phase with empty job and artifact lists.
- Actual: "Invalid template iteration" component errors.
- Cause: missing lists were passed to the template.
- Resolution: default both lists to empty. aiRunWorkspace.
- Regression test: monitor.test.js, "renders a test status without jobs or artifacts".

**D-05 Misleading failure details**

- Reproduce: open a run stopped by HUMAN_REQUIRED, a token limit or a failed CI step.
- Expected: the actual reason.
- Actual: a generic message, or "No automatic remediation" on workflows that use it.
- Cause: the safe-message list did not include these messages.
- Resolution: allow those exact messages. Other text stays hidden. AIRunMonitoringService.
- Regression test: AIChangeSetTest.emptyProposal.

**D-06 Outdated plan and damaged arrows in two guides**

- The master plan still named Sprint 2 as current, and two guides showed `?` instead of arrows. Corrected.

Three earlier Sprint 5 defects were fixed before this step: unclear proposal validation (RUN-000021, 5.6.3), proposals without repository reads (RUN-000022, 5.6.4) and unavailable documentation proposals (RUN-000025, commit 6463f31).

## Deployments

| ID                 | Content                                                    | Result                                     |
| ------------------ | ---------------------------------------------------------- | ------------------------------------------ |
| 0Afaj00000wlzY5CAI | Four product classes, aiRunWorkspace and four test classes | 9 of 9 components, 39 of 39 selected tests |
| 0Afaj00000wm1jZCAQ | AIRemediationTest only                                     | 8 of 8 tests                               |

One attempt between them (0Afaj00000wm1d7CAA) was rolled back because the new test checked the wrong field. No scheduler pause, credential change, workflow change or GitHub write was made. No commit has been made to this repository.

## Final architecture

Salesforce Apex remains the only orchestrator. See [architecture](ARCHITECTURE.md) and [decisions](DECISIONS.md) for detail.

| Object            | Role                                                   |
| ----------------- | ------------------------------------------------------ |
| AI_Agent__c       | Prompts, model, output format, tool grants             |
| AI_Workflow__c    | Versioned definition, read-only once published         |
| AI_Requirement__c | Business request                                       |
| AI_Run__c         | Snapshots, context, status, budget                     |
| AI_Step_Run__c    | One row per attempt with output, trace and errors      |
| AI_Approval__c    | Decision, feedback and the protected publication state |
| AI_Project__c     | Repository, target branch and testing policy           |

- **Workflow nodes:** start, agent, decision, approval, publishChanges, createPullRequest, runAutomatedTests, end.
- **Agent tools:** get repository, list branches, get branch, list directory, read file, get tree. All read-only.
- **Artifacts and approval:** the Developer returns a strict change set. It is stored as a File and the approval binds its version and hash.
- **GitHub:** publication creates one feature branch per run through the Git Data API with no force updates. PRs are drafts by default. Nothing merges.
- **Testing:** monitor or dispatch one approved workflow and match repository, workflow, branch, commit, PR and attempt.
- **Remediation:** opt-in. Analyst, Developer, reviewers and a new human approval, then one more commit on the same branch and PR.
- **Security:** see [E2E-06](#e2e-06-security-no-bypass-found).
- **Recovery:** Queueable chain, claim tokens, finalizer and one hourly reconciliation job.

Decisions made in this step: prompts receive business fields only, human revisions may keep their own cycle's content, and the merge commit is checked only when CI tested it.

## Known limitations

- There is no exactly-once guarantee across Salesforce, GitHub and OpenAI.
- A second correction runs only when a different step fails. The same failing step stops as REPEATED_FAILURE.
- Agents with tools fail on a temporary OpenAI error, including rate limits. Start a new attempt.
- A rate-limited CI dispatch is not sent again and ends in CI_TIMEOUT.
- The three CI retries are shared by the whole gate and do not reset.
- An uncertain branch creation needs a new run.
- Long CI and remediation chains may wait up to an hour for recovery. Ten repeatedly failing runs could delay others.
- The correction scope check is conservative and can block legitimate paths or words such as "ignore".
- One publication, one PR and one CI node per workflow.
- CI step names decide eligibility. A step called "Run tests" can still fail for infrastructure reasons.

## Deferred

Automatic merging, test counts and coverage from CI, raw log analysis, multiple repositories per run, corrections that add files or change tests, File retention, larger recovery batches, and Salesforce validation in GitHub Actions (Sprint 6).

## Manual test script

T1 to T4 need four runs. They call OpenAI and create branches and draft PRs in **kgu2/agentops-sandbox**. Running them is your authorization for those writes. **Do not merge any PR.**

### Setup check

Everything needed already exists. Change nothing unless a value differs.

1. App Launcher → **AgentOps** → **AI Projects** → AgentOps Development. Expect Connected, kgu2/agentops-sandbox, target main, and a testing policy of Monitor existing CI with AgentOps CI. If you save any change, run **Test Connection**, then **Load workflows** and **Save testing policy** again.
2. **Agent Builder**. Expect five active agents. Developer uses GitHub Change Set. Developer and Solution Architect have the six GitHub tools.
3. **Workflow Configuration** → Full SDLC Approval Workflow (test), version 5. Expect Published and active, with 33 maximum steps.
4. Record the current commit of `main` in GitHub.

### T1 Full run with both revisions

1. **Requirements** → **New requirement**:
   - Requirement name: `Sprint 5 acceptance T1`
   - Business requirement: `Create one new file, docs/agentops-acceptance.md, that explains in plain language how AgentOps turns a requirement into a draft pull request. Do not change any other file.`
   - Acceptance criteria: `The file has a title, a numbered list of the main stages and a final newline. No other file changes.`
   - Priority: Medium
   - AI Project: AgentOps Development
   - Published workflow: Full SDLC Approval Workflow (test) · v5
2. Select **Save Draft**, then **Submit & Run**. Confirm, then select **Open new run**.
3. Follow the run in **Run Monitoring**. Open each approval there or from **My Approvals**.

| Stage                        | Action                                                                                                        | Expected                                                           |
| ---------------------------- | ------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------ |
| Business Analyst             | Wait                                                                                                          | Completed with an output                                           |
| Requirements Approval        | Approve                                                                                                       | Architect starts                                                   |
| Solution Architect           | Wait                                                                                                          | Tool history lists repository reads                                |
| Design Approval              | **Request Changes**: `Keep the single file, but add a short section on what the human approves at each gate.` | Only the Architect reruns. A new approval opens in the same run    |
| Design Approval, second      | Compare with the first, then Approve                                                                          | Feedback is addressed. Developer starts                            |
| Developer, QA, Code Reviewer | Wait                                                                                                          | One CREATE. Reviews do not mention an unrelated record status      |
| Final Approval               | **Request Changes**: `Add one sentence stating that AgentOps never merges pull requests.`                     | Developer, QA and Code Reviewer rerun. Old reviews show Superseded |
| Final Approval, second       | Note the File version and branch, then Approve                                                                | Publication starts                                                 |
| Publish Approved Changes     | Wait                                                                                                          | One new feature branch and commit                                  |
| Create Pull Request          | Open the link                                                                                                 | One draft PR with one file                                         |
| Run Automated Tests          | Wait up to 30 minutes                                                                                         | Success for the published commit. No test count is shown           |
| Completed                    | Check                                                                                                         | Run and requirement are Completed                                  |

4. In GitHub confirm the PR contains only the approved file, the commit equals the published SHA, the Actions run belongs to that commit and `main` is unchanged.

Expected history: two Architect attempts, two attempts each for Developer, QA and Code Reviewer, five approvals (Requirements, two Design, two Final) and one attempt each for publish, PR and CI, apart from any technical retries.

### T2 Rejection

1. Create a requirement as in T1 named `Sprint 5 acceptance T2`, using docs/agentops-reject.md.
2. Approve Requirements and Design. At Final Approval enter `Rejected for acceptance testing` and select **Reject**.
3. Expect the run and requirement to be Rejected, no publish step, and no new branch or PR in GitHub.
4. Optional: repeat and reject at Design Approval. Developer must not run.

### T3 Cancellation

1. Create `Sprint 5 acceptance T3`, using docs/agentops-cancel.md. Approve all three gates.
2. When Run Automated Tests starts, select **Cancel run** and confirm.
3. Expect Cancelled with no later steps. The branch and PR remain. GitHub Actions may still finish.
4. Open the CI step. It shows CANCELLED without a page error.

### T4 Remediation

The sandbox pipeline rejects empty Markdown files. This test publishes an empty file to a feature branch, so CI fails without changing `main` or the pipeline.

1. **Workflow Configuration** → v5 → **Create new version**. In the draft open **Nodes** → Run Automated Tests:
   - Failure policy: Start remediation
   - Failure analysis reviewer: QA Engineer
   - Eligible GitHub test or build steps: `Validate documentation`
   - Maximum corrections: 1
2. Leave Maximum steps at 33. **Save draft**, then **Validate**. Expect "Path exceeds max steps." This is the negative configuration test.
3. Set Maximum steps to 53. Save, validate and **Publish**. This version replaces v5 for new runs. To go back, select **Show archived versions**, create a new version from v5 and publish it.
4. Create `Sprint 5 acceptance T4` with the new version:
   - Business requirement: `Create one new file, docs/agentops-remediation-check.md, with no content (zero bytes). This is an authorized check of the CI remediation path. If CI rejects the empty file, adding a single heading line to the same file is within scope.`
   - Acceptance criteria: `The first proposal contains only the empty file. Any correction changes only that file.`
5. Approve each gate after confirming the proposal contains one empty file. Record the first commit and PR number.

| Stage                  | Expected                                                     |
| ---------------------- | ------------------------------------------------------------ |
| Run Automated Tests    | Failed at Validate documentation. The report stays available |
| QA Engineer (analysis) | A separate analysis attempt marked Correction 1              |
| Developer              | One UPDATE to the same file                                  |
| QA and Code Reviewer   | New reviews of the correction                                |
| Final Approval         | A new approval. The branch still ends at the first commit    |

6. Select **Request Changes**: `Keep the file content exactly as proposed. Change only the commit message to "Add heading to remediation check".` Expect a replacement approval, not REPEATED_CORRECTION. The model must keep the content identical for this to exercise D-02.
7. Approve. Expect a second commit whose parent is the first, the same PR number and URL, a new Actions run for the second commit, and Completed.
8. If the Developer declines an empty file or a reviewer answers HUMAN_REQUIRED, the run stops safely. Record the result and try once more. Remediation stays unverified until the full path completes.
9. Optional: repeat and **Reject** the corrective approval. No second commit may appear.

### T5 Compatibility and negative checks

1. **AI Playground**: send a short prompt. Expect a response with token usage.
2. **Agent Builder**: test Business Analyst with a short input. Expect a text response and no workflow run.
3. **Requirements**: choose the workflow without an AI Project and submit. Expect a message asking for a project.
4. **Run Monitoring**: open RUN-000026. Its v5 history, approvals, PR and CI result must still open.

### Evidence to record

- Run number, workflow version and final status for T1 to T4.
- Approval numbers with decisions and File versions.
- Branch, commits, PR links and Actions run links.
- Screenshots of the T1 timeline, both T1 revisions, the T2 rejection, the T4 corrective approval and the completed T4 run.
- The commit of `main` before and after.
- Any unexpected message with its error code.

After recording the evidence, close the test PRs without merging.

## Readiness

| Acceptance criterion                                              | Status                                                      |
| ----------------------------------------------------------------- | ----------------------------------------------------------- |
| Core workflow runs end to end                                     | Met live, repeat in T1                                      |
| Approvals enforced                                                | Met                                                         |
| Revision loops work                                               | Design live. Final outstanding (T1)                         |
| Exact approved artifact published                                 | Met live                                                    |
| PR tracking and CI monitoring                                     | Met live                                                    |
| Corrective publication needs renewed approval, same branch and PR | Mocked. Outstanding live (T4)                               |
| Latest-commit results correlated                                  | Met live for one commit. Corrective commit outstanding (T4) |
| Recovery verified                                                 | Mocked                                                      |
| Existing workflows functional                                     | Automated. Outstanding live (T5)                            |
| No open Critical or High defects                                  | Met                                                         |
| Tests pass, deployment succeeded, scheduler active                | Met                                                         |
| Manual acceptance                                                 | **Outstanding**                                             |
| Documentation current                                             | Met                                                         |

**READY FOR MANUAL ACCEPTANCE.** Move to READY FOR SPRINT CLOSURE after T1 to T5 pass and the evidence is recorded here. Sprint 6 has not started.
