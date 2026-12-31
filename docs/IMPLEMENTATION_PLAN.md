# AgentOps implementation plan

The [root master plan](../AgentOps%20%E2%80%94%20Master%20Implementation%20Plan.md) is the scope baseline. Its checkboxes predate parts of the implementation. Use [implementation status](IMPLEMENTATION_STATUS.md) for deployment evidence.

## Sprint 3 exit

- [x] Verify the five current objects, immutable workflow versions, agent snapshots, sequential dispatch, failure routing, retries, cancellation and recovery in repository tests.
- [x] Submit a bounded synthetic requirement in Creative, verify both agent outputs, historical access, token totals and scheduler restoration.
- [ ] Complete the [Lightning acceptance checks](SPRINT_3_REVIEW.md#manual-verification) and reconcile the existing manager permission set with the requested baseline.

## Sprint 4 exit

- [x] Implement Steps 4.1–4.7 including the builder, bounded revisions and inbox.
- [x] Review source, deploy the Run Monitoring fix and run the [Step 4.8 regressions](SPRINT_4_REVIEW.md).
- [ ] Record scenarios A–I including delivery, reviewer access and scheduler pickup.
- [ ] Resolve architecture exceptions and obtain Sprint 4 acceptance.

## Sprint 5 exit

- [x] Implement Steps 5.1–5.9.1 and deploy them to Creative.
- [x] Complete one live run through publication, draft pull request and passing CI (RUN-000026).
- [x] Run the [Step 5.10 regression and defect review](SPRINT_5_REVIEW.md) with no open Critical or High defects.
- [ ] Pass manual tests [T1–T5](SPRINT_5_REVIEW.md#manual-test-script), including Final Approval revision, rejection and remediation.
- [ ] Obtain Sprint 5 acceptance. The separately authorized Step 6.1 leaves these checks open.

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

See the [roadmap](roadmap-sprint-8-9.md) for scope and exit criteria.

- [x] 8.1 Correct checks on pull requests. Deployed as `0Afaj00000wzEW5CAM` with 172/172 related tests. Not yet verified in a live run.
- [ ] 8.2 Simple app for end users. The **Build** tab is deployed as `0Afaj00000wzSXRCA2` (6/6 related Apex tests, 140/140 LWC tests) and shows existing runs correctly in a browser. RUN-000044 stopped at the Developer because the request named no color. The tab now shows open questions at the first approval. Open: one live run that reaches a pull request from there, and the retired model in AI Playground.
- [ ] 8.3 Repair and recovery.
- [ ] 8.4 Deployment status.
- [ ] 8.5 Closure.

## Sprint 5 step 5.9.1

[Automated test failure remediation](remediation.md) adds an opt-in corrective cycle after verified CI failure. Preserve v5 and configure a separate draft for controlled verification. No automatic merging.
