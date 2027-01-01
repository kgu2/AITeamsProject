# AgentOps implementation plan

The [root master plan](../AgentOps%20%E2%80%94%20Master%20Implementation%20Plan.md) is the scope baseline. Its checkboxes predate parts of the implementation. Use [implementation status](IMPLEMENTATION_STATUS.md) for deployment evidence.

## Sprint 3 exit

- [x] Verify the five current objects, immutable workflow versions, agent snapshots, sequential dispatch, failure routing, retries, cancellation and recovery in repository tests.
- [x] Submit a bounded synthetic requirement in Creative, verify both agent outputs, historical access, token totals and scheduler restoration.
- [x] Complete the [Lightning acceptance checks](SPRINT_3_REVIEW.md#manual-verification). Accepted with [limits](SPRINT_9_REVIEW.md#accepted-limits).

## Sprint 4 exit

- [x] Implement Steps 4.1–4.7 including the builder, bounded revisions and inbox.
- [x] Review source, deploy the Run Monitoring fix and run the [Step 4.8 regressions](SPRINT_4_REVIEW.md).
- [x] Record scenarios A–I. See the [evidence](SPRINT_9_REVIEW.md#sprints-3-to-5).
- [x] Sprint 4 acceptance, with [limits](SPRINT_9_REVIEW.md#accepted-limits).

## Sprint 5 exit

- [x] Implement Steps 5.1–5.9.1 and deploy them to Creative.
- [x] Complete one live run through publication, draft pull request and passing CI (RUN-000026).
- [x] Run the [Step 5.10 regression and defect review](SPRINT_5_REVIEW.md) with no open Critical or High defects.
- [x] Final Approval revision, rejection, cancellation and remediation shown [live](SPRINT_9_REVIEW.md#sprints-3-to-5). The scripted tests T1–T5 were not repeated word for word.
- [x] Sprint 5 acceptance, with [limits](SPRINT_9_REVIEW.md#accepted-limits).

## Sprint 6

See [Step 6.6 validation and acceptance](sprint-6-validation.md) for the regression evidence and remaining live gates.

- [x] 6.1 [Repository-based project context](project-context.md). Keep project knowledge in GitHub and use root AGENTS.md across providers. Salesforce retains configuration, orchestration, approvals, tracking and artifacts. Live agent integration is outside this step.

- [x] 6.2 [Read-only repository exploration](repository-exploration.md). Use existing agent grants, the pinned workflow snapshot and the existing iterative loop. No file mappings or additional storage.

- [x] 6.3 [Autonomous agent tool calling](repository-tool-calling.md). Load authorized instructions at the run commit, replay correlated results through the existing provider protocol and preserve final artifact validation.

- [x] 6.4 [Automatic context and token management](context-budget.md). Budget workflow requests, reuse pinned file results, compact supplemental evidence and preserve exact artifacts.

- [x] 6.5 [Context versioning and traceability](context-traceability.md). Preserve baseline and artifact identities, record bounded execution evidence, display it in Run Monitoring and block publication on target drift.

## Sprint 7

See the [Sprint 7 review](SPRINT_7_REVIEW.md) for evidence, limits and open items.

- [x] 7.1 Isolated execution on GitHub Actions.
- [x] 7.2 Controlled file modification.
- [x] 7.3 Allowlisted commands and tests.
- [x] 7.4 Automatic Developer corrections. Verified with fixtures only.
- [x] 7.5 Independent QA execution.
- [x] 7.6 Agent feedback and revision loops.
- [x] 7.7 Final approval and automated publication. Verified live in RUN-000037.
- [x] 7.8 End-to-end testing and closure. No blocking issue is open.

## Sprint 8

Closed on December 31, 2026. The live checks were completed in step 9.5. See the [Sprint 8 review](SPRINT_8_REVIEW.md) and the [roadmap](roadmap-sprint-8-9.md).

- [x] 8.1 Correct checks on pull requests. RUN-000047 waited for Component checks and passed.
- [x] 8.2 Simple app for end users. RUN-000047 went from the **Build** tab to a pull request. Reviewer warnings are shown before the final approval. AI Playground no longer offers the retired model.
- [x] 8.3 [Repair and recovery](remediation.md). Deployed as `0Afaj00000wzm7xCAA` with 156/156 related tests and active in workflow v6. Two live runs repaired a failed check, and one of them reached Salesforce.
- [x] 8.4 Deployment status in the Build tab. Shows **Deployed** and **Deployment failed** for real merges.
- [x] 8.5 Closure. Regression: 316 AgentOps Apex tests and 27 setup methods passed in `707aj00001eb0lG`, 148/148 Lightning tests, ESLint clean. The same org run has five failures in old sample classes that are not part of this repository. The missing live runs were done in 9.5.

## Sprint 9

Closed on December 31, 2026 with accepted limits. See the [Sprint 9 review](SPRINT_9_REVIEW.md).

- [x] 9.1 Project upkeep. The checks pass on GitHub and the changes are deployed.
- [x] 9.2 [Quality measurement](quality-measurement.md).
- [x] 9.3 Cost and storage. Monthly token budget, cleanup of old Files, related tests only.
- [x] 9.4 [Security tests](security-tests.md). Separate GitHub credentials are built and wait for the owner's second token.
- [x] 9.5 Acceptance and demo, including the live runs left from Sprint 8.
- [x] 9.6 Apex delivery. `WorkingDays` and its test reached Salesforce through a merge. See [how it went](SPRINT_9_REVIEW.md#apex-delivery).

## Sprint 5 step 5.9.1

[Automated test failure remediation](remediation.md) adds an opt-in corrective cycle after verified CI failure. Preserve v5 and configure a separate draft for controlled verification. No automatic merging.
