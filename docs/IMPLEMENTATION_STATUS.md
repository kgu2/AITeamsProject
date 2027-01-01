# AgentOps implementation status

## Steps 9.2 to 9.6

[Sprint 9 review](SPRINT_9_REVIEW.md) · **Closed with accepted limits**

Deployments to myOrg: `0Afaj00000x00ioCAA` (28 components), `0Afaj00000x0CVSCA2` (5 components), `0Afaj00000x0GlxCAE` (cleanup fix), `0Afaj00000x0DJSCA2` (job chain) and `0Afaj00000x0Mg5CAE` (repeated reads, 35/35 tests). New in the org: the field **Monthly Token Budget**, a second GitHub credential without a token, the custom permission and permission set for it, and the monthly cleanup job.

The full regression was not run on the final code, because the daily file limit had about 40 of 2,500 left. The related tests passed.

## Step 9.1 project upkeep

**Deployed and pushed.** Validation `0Afaj00000x00akCAA` in myOrg passed 170/170 tests in 16 classes.

- `.github/workflows/checks.yml` runs lint, Lightning tests, an XML check and a static scan on every push. It has no Salesforce access, so Apex tests still run in the org.
- `package-lock.json` pins all packages. `npm ci` works in a clean copy.
- `npm run scan` runs the same scan locally. It needs the Salesforce CLI with the `code-analyzer` plugin, and Java.
- Scan fixes in six production classes and five test classes. No object, permission or credential changed.

## Sprint 8 closure

[Sprint 8 review](SPRINT_8_REVIEW.md) · **Closed. The live checks were completed in step 9.5**

## Step 7.8 end-to-end testing and closure

[Sprint 7 review](SPRINT_7_REVIEW.md) · **Sprint 7 is ready to close**

The review found no broken transition or approval bypass. It led to one lifecycle test, a Publication section and clearer current step in Run Monitoring, and two corrections in AIToolLoop: a secret scan that misread encrypted reasoning, and a prompt that could make the Developer decline its task.

All 301 Apex tests passed on the deployed code across two runs. The first (`707aj00001eUOx0`) reached the daily file limit of the org, and the 13 affected classes passed 112/112 when repeated (`707aj00001eUpSc`). Lightning tests passed 111/111, ESLint had no findings and the workflow runner tests passed 51/51.

Deployments to myOrg: `0Afaj00000wvfzXCAQ` (5/5), `0Afaj00000ww2CvCAI` (2/2) and `0Afaj00000wwBw9CAE` (29/29). No object, permission or credential changed.

The full live path passed in RUN-000037, which ended with [draft pull request 2](https://github.com/kgu2/agentops-sandbox/pull/2). It is not merged. No blocking issue is open.

<details>
<summary>Step 7.8 file inventory</summary>

Created in AITeamsProject

- `docs/SPRINT_7_REVIEW.md`
- `force-app/main/default/classes/AILifecycleTest.cls`
- `force-app/main/default/classes/AILifecycleTest.cls-meta.xml`

Modified in AITeamsProject

- `AgentOps — Master Implementation Plan.md`
- `docs/IMPLEMENTATION_PLAN.md`
- `docs/IMPLEMENTATION_STATUS.md`
- `docs/sprint-7.md`
- `force-app/main/default/classes/AIFeedbackTest.cls`
- `force-app/main/default/classes/AIPublicationGateTest.cls`
- `force-app/main/default/classes/AIRunMonitoringService.cls`
- `force-app/main/default/classes/AIToolLoop.cls`
- `force-app/main/default/classes/AIToolLoopTest.cls`
- `force-app/main/default/lwc/aiRunWorkspace/__tests__/monitor.test.js`
- `force-app/main/default/lwc/aiRunWorkspace/aiRunWorkspace.html`
- `force-app/main/default/lwc/aiRunWorkspace/aiRunWorkspace.js`
- `force-app/main/default/lwc/aiRunWorkspace/timeline.js`

The separate agentops-sandbox repository has no changes.

</details>

## Step 7.7 final approval and automated publication

[Configuration, checks and manual verification](sprint-7.md) · [Example workflow](workspace-publication.json)

A final approval is bound to one exact implementation and its validation, QA and review evidence. Publication to a feature branch and a draft pull request then follow automatically and are compared with the approved content. AgentOps does not merge.

Salesforce validation `0Afaj00000wvp2oCAA` passed 299/299 Apex tests with no coverage warnings. AIPublicationGate has 98% coverage. Deployment `0Afaj00000wvwKPCAY` passed 25/25. No object, permission or credential changed.

The live check passed in RUN-000037 with [draft pull request 2](https://github.com/kgu2/agentops-sandbox/pull/2). See the [live results](SPRINT_7_REVIEW.md#live-results).

<details>
<summary>Step 7.7 file inventory</summary>

Created in AITeamsProject

- `docs/workspace-publication.json`
- `force-app/main/default/classes/AIPublicationGate.cls`
- `force-app/main/default/classes/AIPublicationGate.cls-meta.xml`
- `force-app/main/default/classes/AIPublicationGateTest.cls`
- `force-app/main/default/classes/AIPublicationGateTest.cls-meta.xml`

Modified in AITeamsProject

- `docs/ARCHITECTURE.md`
- `docs/DECISIONS.md`
- `docs/github-publication.md`
- `docs/github-pull-requests.md`
- `docs/sprint-7.md`
- `force-app/main/default/classes/AIApprovalController.cls`
- `force-app/main/default/classes/AIApprovalIntegrationTest.cls`
- `force-app/main/default/classes/AIApprovalNodeHandler.cls`
- `force-app/main/default/classes/AIApprovalService.cls`
- `force-app/main/default/classes/AICiTest.cls`
- `force-app/main/default/classes/AIDebugCycle.cls`
- `force-app/main/default/classes/AIFeedback.cls`
- `force-app/main/default/classes/AIFeedbackTest.cls`
- `force-app/main/default/classes/AIGitAction.cls`
- `force-app/main/default/classes/AIGitPublication.cls`
- `force-app/main/default/classes/AIGitPublicationTest.cls`
- `force-app/main/default/classes/AIGitPull.cls`
- `force-app/main/default/classes/AIGitPullTest.cls`
- `force-app/main/default/classes/AINodeResult.cls`
- `force-app/main/default/classes/AIQualityGate.cls`
- `force-app/main/default/classes/AIRemediationTest.cls`
- `force-app/main/default/classes/AIRevisionTest.cls`
- `force-app/main/default/classes/AIRunMonitoringService.cls`
- `force-app/main/default/classes/AIRunService.cls`
- `force-app/main/default/classes/AIWorkflowValidator.cls`
- `force-app/main/default/classes/AIWorkspaceInspectionTest.cls`
- `force-app/main/default/lwc/aiApprovalReview/__tests__/review.test.js`
- `force-app/main/default/lwc/aiApprovalReview/aiApprovalReview.html`
- `force-app/main/default/lwc/aiApprovalReview/aiApprovalReview.js`
- `force-app/main/default/lwc/aiRunWorkspace/__tests__/monitor.test.js`
- `force-app/main/default/lwc/aiRunWorkspace/aiRunWorkspace.html`
- `force-app/main/default/lwc/aiRunWorkspace/aiRunWorkspace.js`

The separate agentops-sandbox repository has no changes.

</details>

## Step 7.6 agent feedback and revision loops

[Configuration, limits and manual verification](sprint-7.md#step-76--agent-feedback-and-revision-loops) · [Example workflow](workspace-feedback.json)

QA gates, reviewing agents, the Developer and human approvers can return structured feedback to an allowlisted upstream agent in the same run. The existing engine reruns the target and everything downstream of it. Results are bound to the exact artifacts and design they used, and stale evidence blocks approval and publication. The seven objects, AgentOps_Access, the tool registry, the sandbox workflow and manual publication are unchanged.

Local verification passed 107/107 Lightning tests across 10 suites, ESLint on the Lightning JavaScript and 51/51 workflow runner tests. Salesforce validation-only job `0Afaj00000wvMK9CAM` passed 280/280 Apex tests with no coverage warnings. AIFeedback has 97% coverage. The Apex tests mock GitHub and the model provider.

Deployment `0Afaj00000wvPxxCAE` installed the 26 changed classes and Lightning components in myOrg. No object, permission, credential or other metadata was included in that deployment.

The full live loop passed in RUN-000036 and waits at final approval. It covered a QA failure, a revision, a QA pass, a blocking review, a second revision and a repeat of validation, QA and review. Seven earlier live runs took other paths or stopped for the reasons listed in [live results](sprint-7.md#live-results). Remote Site Settings for 39 more GitHub artifact hosts were added in myOrg with deployment `0Afaj00000wvU3BCAU` after approval by the org owner. The sandbox branches and pull requests did not change. Nothing was published.

<details>
<summary>Step 7.6 file inventory</summary>

Created in AITeamsProject

- `docs/workspace-feedback.json`
- `force-app/main/default/classes/AIFeedback.cls`
- `force-app/main/default/classes/AIFeedback.cls-meta.xml`
- `force-app/main/default/classes/AIFeedbackTest.cls`
- `force-app/main/default/classes/AIFeedbackTest.cls-meta.xml`

Modified in AITeamsProject

- `docs/IMPLEMENTATION_STATUS.md`
- `docs/revisions.md`
- `docs/sprint-7.md`
- `force-app/main/default/classes/AIAgentNodeHandler.cls`
- `force-app/main/default/classes/AIApprovalController.cls`
- `force-app/main/default/classes/AIApprovalIntegrationTest.cls`
- `force-app/main/default/classes/AIApprovalNodeHandler.cls`
- `force-app/main/default/classes/AIApprovalReview.cls`
- `force-app/main/default/classes/AIApprovalService.cls`
- `force-app/main/default/classes/AICiGate.cls`
- `force-app/main/default/classes/AIDebugCycle.cls`
- `force-app/main/default/classes/AIExecutionContext.cls`
- `force-app/main/default/classes/AIGitAction.cls`
- `force-app/main/default/classes/AIGitPublication.cls`
- `force-app/main/default/classes/AIOrchestrationEngine.cls`
- `force-app/main/default/classes/AIQualityGate.cls`
- `force-app/main/default/classes/AIRevisionTest.cls`
- `force-app/main/default/classes/AIRunMonitoringService.cls`
- `force-app/main/default/classes/AIRunService.cls`
- `force-app/main/default/classes/AIToolLoop.cls`
- `force-app/main/default/classes/AIWorkflowDispatcher.cls`
- `force-app/main/default/classes/AIWorkflowValidator.cls`
- `force-app/main/default/classes/AIWorkspaceInspectionTest.cls`
- `force-app/main/default/lwc/aiApprovalReview/__tests__/review.test.js`
- `force-app/main/default/lwc/aiApprovalReview/aiApprovalReview.html`
- `force-app/main/default/lwc/aiApprovalReview/aiApprovalReview.js`
- `force-app/main/default/lwc/aiRunWorkspace/__tests__/monitor.test.js`
- `force-app/main/default/lwc/aiRunWorkspace/aiRunWorkspace.html`
- `force-app/main/default/lwc/aiRunWorkspace/aiRunWorkspace.js`
- `force-app/main/default/lwc/aiRunWorkspace/timeline.js`
- `force-app/main/default/lwc/aiWorkflowNodeEditor/aiWorkflowNodeEditor.html`
- `force-app/main/default/lwc/aiWorkflowNodeEditor/aiWorkflowNodeEditor.js`
- `force-app/main/default/lwc/aiWorkflowWorkspace/__tests__/git.test.js`
- `force-app/main/default/lwc/aiWorkflowWorkspace/definition.js`

The separate agentops-sandbox repository has no changes.

</details>

## Step 7.5 independent QA execution

[Configuration and verification](sprint-7.md#step-75--independent-qa-execution-and-evidence) · [Example workflow](workspace-qa.json) · [Measured local results](sprint-7.md#local-demonstration)

The opt-in QA gate reuses the existing execution lifecycle and Files. A successful plan alone cannot advance the workflow. A passing case needs execution evidence bound to the verified Developer patch and QA artifact. Failed and blocked outcomes stop before review and publication. No QA revision loop is enabled.

Local verification passed 103/103 Lightning tests across 10 suites, ESLint on changed Lightning JavaScript and 51/51 workflow runner tests. The same syntax-valid implementation produced a passing and a failing QA outcome under two different expectations. The runner checks use a fixed module and substitute the Docker boundary. The Salesforce tests mock GitHub and the model provider.

Salesforce validation-only job `0Afaj00000wv0GPCAY` in myOrg passed 201/201 Apex tests with no coverage warnings. The earlier focused run passed its four tests but lacked coverage for the uploaded dependencies. The broader run includes the additional recovery test and regression suites.

Live verification requires the updated sandbox workflow, Salesforce installation and renewed approval of the testing policy fingerprint. Remote main stayed at Step 7.4, `3e786ddd8a788cb4581257177f12aed97ef1b7a6`, before and after the local tests. No live QA dispatch, Salesforce deployment or publication was performed. Playwright and org-based checks remain unsupported.

<details>
<summary>Step 7.5 file inventory</summary>

Created in AITeamsProject

- `docs/workspace-qa.json`
- `force-app/main/default/classes/AIQualityGate.cls`
- `force-app/main/default/classes/AIQualityGate.cls-meta.xml`
- `force-app/main/default/classes/AIQualityGateTest.cls`
- `force-app/main/default/classes/AIQualityGateTest.cls-meta.xml`

Modified in AITeamsProject

- `docs/IMPLEMENTATION_STATUS.md`
- `docs/sprint-7.md`
- `force-app/main/default/classes/AIAgentNodeHandler.cls`
- `force-app/main/default/classes/AIApprovalNodeHandler.cls`
- `force-app/main/default/classes/AICiConfig.cls`
- `force-app/main/default/classes/AICiGate.cls`
- `force-app/main/default/classes/AIExecutionContext.cls`
- `force-app/main/default/classes/AIGitPublication.cls`
- `force-app/main/default/classes/AIRunMonitoringService.cls`
- `force-app/main/default/classes/AIRunService.cls`
- `force-app/main/default/classes/AIToolLoop.cls`
- `force-app/main/default/classes/AIWorkflowValidator.cls`
- `force-app/main/default/classes/AIWorkspaceInspectionTest.cls`
- `force-app/main/default/classes/AIWorkspaceValidation.cls`
- `force-app/main/default/lwc/aiApprovalReview/aiApprovalReview.html`
- `force-app/main/default/lwc/aiRunWorkspace/__tests__/monitor.test.js`
- `force-app/main/default/lwc/aiRunWorkspace/aiRunWorkspace.html`
- `force-app/main/default/lwc/aiRunWorkspace/aiRunWorkspace.js`
- `force-app/main/default/lwc/aiWorkflowNodeEditor/aiWorkflowNodeEditor.html`
- `force-app/main/default/lwc/aiWorkflowNodeEditor/aiWorkflowNodeEditor.js`
- `force-app/main/default/lwc/aiWorkflowWorkspace/__tests__/workspace.test.js`
- `force-app/main/default/lwc/aiWorkflowWorkspace/definition.js`
- `scripts/verify-workspace.cjs`

Modified in the separate agentops-sandbox repository

- `.github/workflows/agentops-inspect.yml`

</details>

## Step 7.4 automatic Developer corrections

[Configuration, limits and manual verification](sprint-7.md#step-74--automatic-developer-corrections) and [example workflow](workspace-debugging.json). Salesforce validation-only job `0Afaj00000wuxlZCAQ` in myOrg passed 196/196 Apex tests with no coverage warnings. No metadata was deployed. The selected tests include mocked fail-then-pass and two-failures-then-pass runs, stale patch rejection and recovery of a potentially dispatched request. Local checks passed 101/101 Lightning tests across 10 suites, ESLint on the changed Lightning JavaScript and 41/41 runner tests. The local syntax fixture used real Git and Node with the Docker boundary substituted.

Live end-to-end verification is pending. The sandbox remote main stayed at `086a90f0bcae947735c583d67b132ad025326209` before and after local checks. It still has the Step 7.1 workflow. Release the reviewed sandbox workflow, install the Salesforce changes and reapprove the workflow fingerprint before live testing. No pushes, remote dispatches or publication were performed.

<details>
<summary>Step 7.4 file inventory</summary>

Created in AITeamsProject

- `docs/workspace-debugging.json`
- `force-app/main/default/classes/AIDebugCycle.cls`
- `force-app/main/default/classes/AIDebugCycle.cls-meta.xml`
- `force-app/main/default/classes/AIDebugCycleTest.cls`
- `force-app/main/default/classes/AIDebugCycleTest.cls-meta.xml`

Modified in AITeamsProject

- `docs/IMPLEMENTATION_STATUS.md`
- `docs/sprint-7.md`
- `force-app/main/default/classes/AIAgentNodeHandler.cls`
- `force-app/main/default/classes/AIApprovalNodeHandler.cls`
- `force-app/main/default/classes/AIChangeSet.cls`
- `force-app/main/default/classes/AICiConfig.cls`
- `force-app/main/default/classes/AICiGate.cls`
- `force-app/main/default/classes/AIExecutionContext.cls`
- `force-app/main/default/classes/AIGitPublication.cls`
- `force-app/main/default/classes/AIRemediation.cls`
- `force-app/main/default/classes/AIRunMonitoringService.cls`
- `force-app/main/default/classes/AIRunService.cls`
- `force-app/main/default/classes/AIToolLoop.cls`
- `force-app/main/default/classes/AIWorkflowValidator.cls`
- `force-app/main/default/classes/AIWorkspaceInspectionTest.cls`
- `force-app/main/default/classes/AIWorkspaceValidation.cls`
- `force-app/main/default/lwc/aiApprovalReview/__tests__/review.test.js`
- `force-app/main/default/lwc/aiApprovalReview/aiApprovalReview.html`
- `force-app/main/default/lwc/aiRunWorkspace/__tests__/monitor.test.js`
- `force-app/main/default/lwc/aiRunWorkspace/aiRunWorkspace.html`
- `force-app/main/default/lwc/aiRunWorkspace/aiRunWorkspace.js`
- `force-app/main/default/lwc/aiWorkflowNodeEditor/aiWorkflowNodeEditor.html`
- `force-app/main/default/lwc/aiWorkflowNodeEditor/aiWorkflowNodeEditor.js`
- `force-app/main/default/lwc/aiWorkflowWorkspace/__tests__/workspace.test.js`
- `scripts/verify-workspace.cjs`

Modified in the separate agentops-sandbox repository

- `.github/workflows/agentops-inspect.yml`

</details>

## Step 7.3 controlled validation

[Validation operations and verification](sprint-7.md) are opt-in after verified application. Salesforce validation-only job `0Afaj00000wtsnxCAA` passed 158/158 Apex tests with no coverage warnings. No metadata was deployed. Local tests passed 100/100 Lightning tests in 10 suites and 39/39 runner tests. The runner tests used real Git and fixture processes, with the Docker boundary substituted. The sandbox remote main stayed at `086a90f0bcae947735c583d67b132ad025326209` before and after testing. That remote lacks the updated workflow. Live success and failure, container isolation and dependency installation still need hosted verification.

## Step 7.2 verified workspace changes

[Application and verification](sprint-7.md#step-72--apply-and-verify-a-developer-change-set) adds an optional action between Developer and QA. Use the [example definition](workspace-application.json) for a separate workflow. This preserves the original proposal, records the verified diff and manifest in the step report and saves a separate patch File.

Salesforce Apex validation-only job `0Afaj00000wtq2zCAA` passed 114/114 tests with no coverage warnings after including the Step 7.1 AIGitHubClient and AIGitAction dependencies. No metadata was deployed. Local checks passed 26/26 runner tests and 100/100 Lightning tests across 10 suites with the API version check skipped. The changed workflow remains local in the sandbox. Remote main stayed at `086a90f0bcae947735c583d67b132ad025326209`. Live application awaits workflow publication, Salesforce installation and reapproval of the updated workflow fingerprint.

## Step 7.1 isolated execution

[Inspection workflow, setup and verification](sprint-7.md) implemented. Salesforce validation-only job `0Afaj00000wtkonCAA` passed 98/98 tests with no coverage warnings. No deployment occurred. YAML parsing, Bash syntax and five local input and HEAD checks passed.

The Step 7.1 inspection workflow is present on main in the independent `kgu2/agentops-sandbox` repository. See [repository roles](ARCHITECTURE.md#repository-roles).

## Step 6.6 integration review

Creative Developer Edition test run `707aj00001eKqlRAAS` completed 237/237 methods across 28/28 classes with zero failures. Jest passed 99/99 tests in 10 suites with the API version check skipped. The first CLI invocation rejected the class argument before execution. The corrected comma-separated selection ran the full suite. No runtime metadata fix was required.

Live GitHub reads verified root AGENTS.md at `9c73a06e58c7d0b2f117763e2371b567bb0257c1`. The complete main tree had only README.md, AGENTS.md and the Actions workflow. Both existing PR branches also lacked application code. The active workflow requires requirements, design and final approval. Its shared QA and reviewer agents have no tool grants. See [Sprint 6 validation](sprint-6-validation.md) for the acceptance gates.

## Step 6.5 context versioning and traceability

Creative Developer Edition (`agentops-dev`) deployment `0Afaj00000wsci1CAA` succeeded with all 13 components and 237 Apex tests across 28 classes. The earlier attempt `0Afaj00000wsY1hCAE` rolled back after a test selected the wrong active run. The corrected fixture passes with the authorization guard intact. All 99 Jest tests in 10 suites passed with the runner's API version check skipped (runner 60, project 67). ESLint and formatting checks passed.

Run Monitoring now shows the pinned repository baseline, source reads, tool history and artifact versions. A read-only Creative check confirmed that RUN-000027 retained its original commit and tool trace and showed `NOT_RECORDED` for historical instruction status. Drift and approval tests used mocked GitHub responses. UI verification used Jest. No live publication or merge was performed.

See [context traceability](context-traceability.md) for persistence, limits and manual verification.

## Step 6.4 context and token management

Creative Developer Edition deployment `0Afaj00000wrfrhCAA` succeeded with 8/8 components and 234/234 tests across 28 AgentOps classes. Jest passed 98/98 across 10 suites. [Context budgeting and verification](context-budget.md) describes the automatic output reserve, per-step duplicate prevention, deterministic compaction and diagnostics.

An initial compile attempt failed on a local name collision. The corrected focused deployment `0Afaj00000wrYYQCA2` passed 55/55 tests. Independent regression `707aj00001eJtd1AAC` passed 233 methods before the final deployment added shared-version coverage and exposed the counters in Run Monitoring. Controlled pressure tests used mock responses and synthetic context. No live provider request, repository write or job pause was needed.

## Step 6.3 autonomous agent tool calling

Creative Developer Edition deployment `0Afaj00000wrY5aCAE` passed 43/43 focused tests and deployed four classes. Jest passed 98/98. [Execution and manual verification](repository-tool-calling.md) cover instruction access, provider replay, recovery and limits.

Initial regression `707aj00001eJpvSAAS` exposed six failures in the simulated revision and correction sequences. Both fixtures needed to advance through the instruction checkpoint before sending the first model request on an existing snapshot. Test-only deployment `0Afaj00000wrrXpCAI` updated three test classes and passed all 229 tests across 28 AgentOps classes, including the verified PR head assertion and malformed response cases. Application code remained unchanged after the live run.

The authorized live check used an isolated text-only Code Reviewer with the three exploration grants. RUN-000027 completed on project `a1Gaj0000GcIFk5EQG` at commit `9c73a06e58c7d0b2f117763e2371b567bb0257c1`. The requirement asked how CI works without specifying a directory, file or tool. Root AGENTS.md loaded in 159 ms. The model chose four reads and returned a final answer in round five, using 5,801 reported tokens and no retries.

| Round | Selected operation                             | Result                              |
| ----- | ---------------------------------------------- | ----------------------------------- |
| 1     | list_files at root                             | OK, 264 ms                          |
| 2     | list_files at .github                          | OK, 306 ms                          |
| 3     | list_files at .github/workflows                | OK, 274 ms                          |
| 4     | read_file at .github/workflows/agentops-ci.yml | OK, 252 ms                          |
| 5     | Final analysis                                 | Saved and transitioned to Completed |

The saved output identified the automated-tests job, ubuntu-latest runner, PR and manual triggers, documentation checks and git integrity check. Comparison with the pinned YAML confirmed those details. The agent did not need search_code. Mocked sequential calls covered all three tools. The test workflow is archived and its reader inactive with empty grants. The requirement, run and test configuration remain in Creative. No target repository changes or CI dispatch occurred.

## Step 6.2 repository exploration

Creative Developer Edition deployment `0Afaj00000wmD3BCAU` succeeded with 6/6 components and 37/37 focused tests. [Three read-only tools](repository-exploration.md) extend the existing GitHub handler and use the existing workflow snapshot. Creative regression `707aj00001e9z6LAAQ` passed all 28 AgentOps classes (225 tests plus 18 setup methods). Jest passed 98/98 across 10 suites.

The executor verified list_files, read_file and search_code against connected project `a1Gaj0000GcIFk5EQG` at `9c73a06e58c7d0b2f117763e2371b567bb0257c1`. The root contained three visible entries, the read returned 49 characters and search scanned three files with a path match. A separate read and search confirmed a content line at the same revision as that read. No model call was made in these checks. The dedicated verification reader remains inactive with empty grants. Existing agent assignments, approvals and publication behavior are unchanged.

## Step 6.1 repository-based project context

[Service contract and manual verification](project-context.md). Creative Developer Edition deployment `0Afaj00000wm6zNCAQ` succeeded for 3/3 Apex classes and 26/26 focused tests. The first attempt `0Afaj00000wm6g1CAA` rolled back after the mock connection setup failed. The retry isolated verification with Test.startTest and Test.stopTest.

Creative RunLocalTests `707aj00001e9ElzAAE` passed 316/321 results overall. All 28 repository classes passed with 240 successful results including 18 setup methods (222 tests). Five failures outside this repository remain in DataGenerationTest (contact count), DailyLeadProcessorTest (expired schedule) and TestPropertyController (three missing street address failures). Jest passed 98/98 across 10 suites.

The read-only example returned MISSING_INSTRUCTIONS with one warning for project `a1Gaj0000GcIFk5EQG` at `ac178d1d68f2c98f636dccd89fe643d1e0c628b6`. Successful decoding was tested with mocks. No sample was added to the target repository. Sprint 5 manual acceptance remains open.

## Step 5.10 end-to-end testing and closure

**READY FOR MANUAL ACCEPTANCE.** Sprint 5 stays open until the [manual test script](SPRINT_5_REVIEW.md#manual-test-script) passes. Creative deployment 0Afaj00000wlzY5CAI fixed five Medium and Low defects. The full Apex regression afterwards passed 215/215 unique methods with 92.1% coverage of repository classes. A later test-only deployment, 0Afaj00000wm1jZCAQ, added one method and passed 8/8. Jest passed 98/98. The recovery job, credentials and workflow v5 were unchanged.

RUN-000026 completed the publication, pull request and CI path live, which resolves the live PR and CI checks listed as pending under Steps 5.7 and 5.9 below. Final Approval revision, rejection and remediation are still unverified live. See the [Sprint 5 review](SPRINT_5_REVIEW.md).

## Step 5.9.1 automated test failure remediation

Creative validation 0Afaj00000wlpTtCAI passed 214/214 Apex tests. Quick deployment 0Afaj00000wlE7nCAE succeeded. Local Jest passed 96/96. AIRemediation covered 260 of 269 executable lines. The existing hourly recovery job remained scheduled. Full SDLC v5 remains active and unchanged at 33 steps. An in-memory one-cycle configuration using qa, Validate documentation and 53 steps passed server validation after deployment. [Configuration and manual verification](remediation.md) cover remaining live acceptance. GitHub and model traffic in tests used mocks.

## Step 5.9 GitHub Actions

Deployed to Creative via validation 0Afaj00000wlLijCAE (205/205 Apex tests) and quick deployment 0Afaj00000wl7r5CAA. All 94 local Jest tests passed. Existing hourly recovery job 08eaj00001KJ1XRAA1 remained scheduled.

The optional Run Automated Tests gate monitors push or PR executions or dispatches an approved workflow. Existing projects default to disabled. See [configuration, recovery and manual verification](github-actions.md). GitHub tests used mocks. Live CI verification remains pending an authorized repository pipeline and change.

## Step 5.8 workflow safeguards

Creative validation 0Afaj00000wh2pyCAA passed 191/191 AgentOps Apex tests across 24 classes. Quick deployment 0Afaj00000whFVSCA2 succeeded using that validation. Coverage included 232/246 locations for AIWorkflowValidator, 533/551 for AIGitPublication, 336/347 for AIGitPull, 512/565 for AIRunService and 303/368 for AIWorkflowDispatcher. Jest passed 91/91 tests across ten suites and ESLint passed. The original hourly job 08eaj00001KJ1XRAA1 remained WAITING with a next fire time. No live GitHub mutations or live end-to-end run were performed.

[Gap analysis and ten verification scenarios](workflow-safeguards.md) cover the approval and assessment chain, PR-only retry, interrupted publication, cancellation and external testing prerequisites. Existing step history and configuration were preserved.

## Step 5.7 GitHub pull request creation and tracking

The builder supports optional Publish Approved Changes and Create Pull Request steps. The run workspace shows the PR link, publication identity and status refresh. Existing definitions keep their prior execution path. See the [credential, configuration and verification guide](github-pull-requests.md). The Step 5.6 sandbox user reported successful branch and commit creation. No live PR was created during implementation.

Creative validation 0Afaj00000whXKHCA2 passed all 188 tests across 24 AgentOps Apex test classes. Covered locations included AIGitAction 84/87, AIGitPull 322/333, AIGitPublication 472/490, AIRunController 44/55 and AIStepRunTrigger 8/8. Quick deployment 0Afaj00000whWHmCAM succeeded using that validation. Jest passed 88/88 across ten suites and ESLint passed for all four changed bundles. The existing hourly recovery job, credentials and business records were left in place. Live PR verification remains outstanding.

## Step 5.6.4 · Required repository inspection

Creative deployment 0Afaj00000wgv6xCAA passed all 176 AgentOps Apex tests. RUN-000022 stopped after a model response with zero tool calls. New proposal attempts require a successful tree, directory or file read before requesting structured output. Tests cover zero-call rejection, empty and unavailable proposals, safe diagnostic display, and mocked generation through publication. A live rerun remains outstanding.

## Step 5.6.3 · Structured proposal generation

Creative deployment 0Afaj00000wbK81CAE passed 174/174 AgentOps Apex tests. The proposal tool loop requests a strict response schema and accounts for it in the request budget. The validator now identifies which top-level field failed without retaining rejected file bodies. RUN-000021 failed after four successful GitHub reads. Its exact rejected field is unknown. Live provider verification requires a fresh attempt.

## Step 5.6.2 · Upstream revisions

Creative deployment 0Afaj00000wbEKLCA2 passed 173/173 AgentOps Apex tests. All 86 Jest tests passed. Final Approval can return feedback to Developer and rerun QA and Code Reviewer on the revised proposal. The previous gate and its File remain historical. See [revision setup](revisions.md).

## Step 5.6.1 · December 28, 2026

Creative deployment 0Afaj00000wbBXlCAM passed 172/172 AgentOps Apex tests. Jest passed 85/85 and ESLint passed on the three changed bundles. The publication test now exercises Developer → QA → Code Reviewer → Final Approval and verifies the bound Developer source. The existing agent and workflow records were left unchanged. See [configuration](github-publication.md).

## Step 5.6 · December 28, 2026

Local implementation covers Developer proposals, File and approval binding, side-by-side review and Queueable Git Data publication. [Configuration and verification guide](github-publication.md). Direct Jest passed 85 tests in 9 suites. Creative deployment 0Afaj00000wb2kbCAA succeeded with 171/171 tests across all 23 AgentOps test classes. Coverage was 178/181 locations for AIChangeSet, 352/370 for AIGitPublication and 14/15 for AIGitBinding. The earlier org-wide run also reported unrelated DailyLeadProcessorTest and DataGenerationTest failures outside this suite. The recovery schedule was temporarily removed and restored as 08eaj00001KJ1XRAA1. No live GitHub write, token change or pull request.

## Step 5.5 follow-up — December 28, 2026

Creative deployment 0Afaj00000waCcLCAU passed 154/154 Apex tests, including the six-read batch observed in RUN-000017, excess-call correlation and final-only generation. AIToolLoop covered 338/353 locations and AIGitHubToolHandler 160/191. The recovery schedule was restored as 08eaj00001KIKYvAAP, WAITING under the original owner with the same hourly schedule and next fire time. No live workflow retry was started. See [batch limits and retry instructions](repository-tool-calling.md).

## Sprint 5, Step 5.5 — December 28, 2026

Creative (00D4x000004zpcrEAA) validation 0Afaj00000wa5kYCAQ passed 79 selected tests. Deployment 0Afaj00000wa6yLCAQ deployed 24 components and passed 150/150 repository Apex tests, including ten AIToolLoopTest methods. Deployment coverage across 17 changed production Apex classes was 2376/2595 locations (91.6%). All 83 Jest tests passed and ESLint passed on the three affected bundles.

The approved temporary reconciliation job pauses were restored after validation and deployment. Final job 08eaj00001KGDIOAA5 was WAITING with the same owner, hourly America/New_York schedule and 23:00 UTC next fire time. No credentials, workflow definitions, project records or agent grants were changed. No live end-to-end model/GitHub run or interactive browser acceptance was performed. See the [execution design and manual test plan](repository-tool-calling.md).

## Sprint 5, Step 5.4 — December 28, 2026

Creative deployment 0Afaj00000wa1QnCAI succeeded with 31 components and 140/140 repository Apex tests. The separate registry validation 0Afaj00000wa17RCAQ passed 18 tests. Jest passed 81/81 and Agent Builder ESLint passed. Coverage was 114/116 registry, 80/91 executor, 152/162 handler, 17/17 types and 1/1 trigger locations. The hourly workflow reconciliation job was restored as 08eaj00001KHIEHAA5 in WAITING with the same owner, time zone, schedule and next fire time.

The [manual verification script](../scripts/apex/verifyAgentTools.apex) discovered six authorized functions and successfully executed all six [read tools](agent-tools.md) against kgu2/AITeamsProject with no truncation. An unauthorized agent, missing project and traversal path made zero callouts. Both temporary agents and the temporary project were removed. Existing assignments and project settings were preserved. Agent Builder browser acceptance remains open. There is no automatic LLM tool loop or workflow execution binding.

## Sprint 5, Step 5.3 — December 28, 2026

Option A approved creation of AI_Project__c as the seventh AgentOps object. Creative (00D4x000004zpcrEAA) validation 0Afaj00000wZwPVCA0 passed 12 project tests. Deployment 0Afaj00000wZjyYCAS succeeded with 19 components and 132/132 repository Apex tests. Coverage was 198/202 service, 33/33 controller and 1/1 trigger locations. Jest passed 80/80 including five project UI tests. Component ESLint passed.

Live controller verification on a temporary private AI Project retrieved branches for kgu2/AITeamsProject, connected using the default master, invalidated on target edit, reconnected with explicit master and cleared status on disable. The temporary project was deleted. Creative's Project__c, GitHub credentials and workflows were untouched. [Manual Lightning acceptance](project-github.md) and concurrent browser checks remain open.

## Sprint 5, Step 5.2 — December 28, 2026

Creative (00D4x000004zpcrEAA) Apex-only deployment 0Afaj00000wZKH2CAO succeeded. All 120 tests across 18 repository test classes passed, including the original connection tests. Deployment coverage was 231/247 service, 133/146 client and 17/18 connection locations. No credentials, assignments, objects or workflows changed.

Live Execute Anonymous checks returned HTTP 200 for all eight [GitHub reads](github-service.md) using the existing Named Credential and workspace origin kgu2/AITeamsProject. Verified login, quota, repository, one branch, default branch details, 16 root entries, 1,251 decoded README bytes and 16 nonrecursive tree entries. This resolves the previously pending Step 5.1 authentication and repository checks for this target. Other repositories and recursive trees were not verified live.

## Sprint 5, Step 5.1 — December 28, 2026

Creative (agentops-dev, 00D4x000004zpcrEAA) deployment 0Afaj00000wZjnFCAS succeeded with five components and 112/112 tests across all 17 repository Apex test classes. The earlier RunLocalTests attempt 0Afaj00000wZib3CAC passed all five GitHub mocks but failed two of 167 tests outside this repository (DailyLeadProcessorTest scheduling and DataGenerationTest contact count). Neither was changed.

Pending [manual token setup and live verification](github-connectivity.md). No authenticated GitHub response has been verified. No repository writes, new objects or new permission sets. Sprint 4 manual acceptance remains open.

## Sprint 4.8 follow-up — December 27, 2026

Creative deployment 0Afaj00000wSHxNCAW corrected [workflow prompt duplication, budget estimates, credential scanning and diagnostics](orchestration.md). All 107 deployment tests passed after correcting test isolation. Post-deployment Apex run 707aj00001dVHyc passed 42/42 with no skips. All 75 Jest tests, ESLint and changed Apex formatting passed. The recovery job was restored after each pause. Job 08eaj00001K40bmAAB was WAITING hourly in America/New_York under the original owner.

Read-only reconstruction of RUN-000014 produced a 26,921-character Developer prompt with an estimated 14,256-token input reserve. RUN-000015 QA shrank from 323,976 to 66,316 characters. The deployed credential scan completed on both reconstructed prompts and on the original full QA prompt. Checks performed zero DML and zero provider calls. Existing failed runs remain unchanged. Live acceptance through Code Reviewer and Final Approval remains open.

## Sprint 4, Step 4.8 — December 27, 2026

[Conditional pass and manual runbook](SPRINT_4_REVIEW.md). Steps 4.5–4.7 added revisions, visual gate configuration, notifications and My Approvals. Creative deployment 0Afaj00000wRqkHCAS corrected stale deliverable display. Apex passed 113/113 and a post-deployment subset passed 38/38. Jest passed 73/73. The hourly job remained WAITING. Real delivery, sharing, concurrent sessions and full Lightning acceptance remain open.

## Sprint 4, Step 4.4 — December 27, 2026

[Run Detail approval review and UI verification](approvals.md#verify-through-lightning) deployed to Creative as `0Afaj00000wQEigCAG` with 52 selected tests passing. AgentOps Apex run `707aj00001dQTvp` passed 100 results with 90% test-run coverage and 88% for AIApprovalController. Seven Jest suites passed 60 tests. ESLint passed for both LWC bundles.

Verified AgentOps_Access controller access and the unchanged WAITING recovery job `08eaj00001JzMlJAAV`. Deployment required no scheduler pause. The APPROVAL_DEMO43_V1 sample was absent. Browser acceptance and live provider execution remain unverified. No global inbox, builder configuration or revision loop was added.

## Sprint 4, Step 4.3 — December 27, 2026

[Approval gates and manual verification](approvals.md) are deployed to Creative (00D4x000004zpcrEAA). Deployment `0Afaj00000wQjBNCA0` passed 62 selected tests. Deployment `0Afaj00000wQjw9CAC` synced lint-only run monitoring changes. Apex run `707aj00001dR2YN` reported 96 passing results with 90% test-run coverage, including 100% for AIApprovalNodeHandler and 87% for AIApprovalService. All 49 Jest tests passed. The five demo scripts compiled in disabled branches and the demo JSON validated in memory. No live provider run was launched.

The approved temporary scheduler pause ended with exactly one WAITING job, `08eaj00001JzMlJAAV`, using the original owner, America/New_York zone and hourly expression. Independent transaction races and live scheduled pickup remain unmeasured. The approval workspace and revision loop remain deferred.

## Sprint 3, Step 3.8 — December 27, 2026, acceptance open

Creative deployments `0Afaj00000wNqZBCA0` and `0Afaj00000wNpLOCA0` succeeded. The final deployment passed all 71 Apex test methods. Direct Jest passed 49 tests. RUN-000011 completed the Account Management Workspace workflow in 72 seconds using 5,177 recorded tokens. Historical monitoring returned both deliverables after a redaction fix. Exactly one hourly recovery schedule was restored.

See the [review](SPRINT_3_REVIEW.md) for the browser acceptance checklist, pre-existing second permission set, coverage scope and formatting findings. Sprint 3 remains open. Sprint 4 has not started.

## Sprint 3, Step 3.7 — deployed December 27, 2026

The Run Monitoring tab is available in Creative Developer Edition. Requirements opens the selected run through Lightning navigation state. The deployment added aiRunWorkspace, AIRunController, AIRunMonitoringService and AIRunMonitoringTest, extended AIAsyncWorkflowTest and updated the existing AgentOps app and AgentOps_Access. No scheduled classes or production settings changed.

### Deployment and tests

- Initial deployment `0Afaj00000wNlMbCAK` passed 33 tests. UI update `0Afaj00000wNlmPCAS` fixed polling observed in Lightning. Final deployment `0Afaj00000wNmovCAC` passed all 67 repository Apex tests. The final local run passed all 48 Jest tests across six suites.
- The existing HTTP 429 mock verified both attempts remained available with the same logical sequence. Jest verified grouping, visibility changes, backoff, terminal cleanup, safe text rendering and cancellation confirmation. Pagination tests use small page sizes to exercise cursor boundaries. No large-scale load test was performed.
- Exactly one hourly recovery job remained active throughout verification. Job `08eaj00001JsAyOAAV` was WAITING with next execution December 27 at 03:00 America/New_York (08:00 UTC). It did not need to be unscheduled.

### Lightning verification

- Submitted **AgentOps 3.7 Monitor Renewal** through Requirements using Software Development v1 and followed Open new run to RUN-000008 (`a1Caj00005oST9NEAW`). All four asynchronous steps completed in 41 seconds. Recorded tokens were 770 for Business Analyst and 1,685 for Solution Architect, totaling 2,455 against a 100,000 ceiling. Both the run and requirement reached Completed. Verified both agent outputs in Lightning and confirmed that the Architect input contained the serialized BA output. Reopened historical RUN-000007.
- The first live session did not update automatically. After the polling change, observed repeated five-second refreshes from both navigation paths on RUN-000009. This separate synthetic run was initialized with a 100-token ceiling and left undispatched. Cancelled it through the confirmation dialog. Salesforce persisted Cancelled and the refresh timestamp stopped advancing.
- Automatic approval review blocked a manual attempt to advance the cancellation fixture because it could trigger provider work. No manual dispatch occurred. A post-fix live timeline gaining new nodes was not observed. Jest verified that a refresh adds newly returned attempts. For the next approved live test, keep the selected run open from submission through completion and verify timeline growth without manual refresh.
- Large file metadata access was tested in Apex. Interactive Salesforce Files download and clipboard permissions were not verified in Lightning. The workflow selector is limited to 500 versions and average duration uses at most 500 completed runs. See [metric definitions](DECISIONS.md) and [architecture](ARCHITECTURE.md).

Step 3.8 verification is recorded above.

## Sprint 3, Step 3.6 — verified December 27, 2026

Deployed to Creative Developer Edition (`agentops-dev`, org `00D4x000004zpcrEAA`). Deployment `0Afaj00000wNjr3CAC` passed 29 selected Apex tests. The scheduled reconciliation job blocked the initial validation. With approval, the verified waiting job was paused while no runs were active and recreated with the same owner, time zone and hourly schedule. Salesforce subsequently reported WAITING. Deployment `0Afaj00000wNgEsCAK` added in-page draft recovery on Lightning tab recreation. No production deployment.

### Verification

- All 63 repository Apex tests passed in the org's local test run. The org reported 144 of 149 tests passing. Three TestPropertyController tests lacked Street_Address__c, DataGenerationTest expected six contacts and DailyLeadProcessorTest used a schedule that could never fire. These classes are outside this repository.
- All 41 Jest tests across five suites passed. ESLint passed for the workspace. The follow-up tests cover failed and cancelled retries, confirmation refusal and refresh after a simulated competing submission. Apex tests cover stale revisions and replayed requests. Automatic approval review blocked a simultaneous two-tab live submission due to the risk of duplicate provider charges. Concurrent database locking was not independently measured.
- In Lightning, created **AgentOps 3.6 Library Renewal**, saved without a workflow, reopened it, edited criteria and context, and saved again. Reviewed the Software Development v1 preview, confirmed execution and observed exactly one run in history. The requirement became read-only and the history link opened the run page.
- Requirement `a1Baj00001ez5PpEAI` and RUN-000007 (`a1Caj00005oSLerEAG`) completed in 30 seconds. Four asynchronous steps completed. The Business Analyst used 1,134 tokens and the Solution Architect used 1,821. The stored Architect input contained the serialized BA output. Total recorded usage was 2,955 tokens against the published 100,000-token ceiling. Only the live UI verification used the provider.
