# Sprint 4 review and closeout

27 December 2026 · Creative · Step 4.8 · **CONDITIONAL PASS**

The automated suite passed and the Run Monitoring fix deployed. Lightning acceptance, actual bell delivery, least-privilege sharing across users and concurrent sessions still need evidence. Keep Sprint 4 open for sign-off. No Sprint 5 work was started.

## Scope and evidence

The working tree started clean at f415546. The range 8e54b04..f415546 covers 104 files across seven implementation commits. I compared [approval notes](approvals.md), [revision notes](revisions.md), [builder results](workflow-builder-approvals.md), [inbox results](my-approvals.md) and implementation status against source, tests and targeted Creative queries. Historical deployment counts are separate from this review. This was not a byte comparison of every deployed component.

| Step | Implementation and automated evidence | Still open |
| --- | --- | --- |
| 4.1 f733c57 | Private approval, unique key, restricted relationships, validation rules, AIApprovalTest | Audit effective grants in real profiles |
| 4.2 f97a7a3 | AIApprovalService, assignment, decision, replay, sharing and negative service tests | Simultaneous users |
| 4.3 246bbfc | Handler, state changes, dispatch and recovery integration tests | Live scheduler observation |
| 4.4 173febc | Controller, Run Monitoring, timeline and review Jest tests | Desktop navigation and actual Files |
| 4.5 95bca9e | AIRevisionTest covers snapshots, feedback, retry, replacement, cap, cancellation and rollback | Two independent loops in the full graph |
| 4.6 08620da | Editor, JSON round-trip, validator and version tests | Reopen and publish through Lightning |
| 4.7 f415546 | Assignment-scoped pages, notification mocks, message channel and navigation tests | Bell, access and count across sessions |
| 4.8 | Review, regression, UI correction, Creative deployment and runbook complete | A–I and final acceptance |

## Architecture and lifecycle

Creative EntityDefinition and the repository agree on six private objects of the seven specified. AI_Agent__c stores configuration, AI_Workflow__c stores versioned JSON, AI_Requirement__c holds submitted work, AI_Run__c stores snapshots and progress, AI_Step_Run__c records attempts and AI_Approval__c records reviews. AI_Project__c is absent. No project filter or relationship is available. Creative has AgentOps_Access plus the existing AgentOps_Workflow_Manager for Manage_AI_Workflows. Merging these could elevate ordinary users. Both differences need an owner decision. No new object, scheduler, external orchestrator or privilege was added. There is no customMetadata directory or custom metadata type in this source tree. Sprint 4 uses workflow JSON, existing credentials and native notification metadata. The model provider performs agent work only.

AIWorkflowParser and AIWorkflowValidator check the graph before publication. Draft saves parse JSON and use caller rights and a revision check. Invalid graphs can remain drafts. Management permission gates publication, cloning and archiving. Trigger guards protect published versions. Run creation snapshots the graph and agent configuration. Decisions use the snapshot even after a new version activates.

AIWorkflowDispatcher claims an execution and chains AIWorkflowExecutionQueueable. AIApprovalNodeHandler returns waiting without a provider request. AIRunService persists the waiting step, approval and run marker in one transaction. There is no downstream dispatch while waiting. The requirement stays In Progress. The gate does not count as completed until resolved.

| Pending becomes | Step and run effect |
| --- | --- |
| Approved | Step Completed, outcome Approved. Resume In Progress at the approved edge. |
| Changes Requested | Step Completed with that outcome. Resume In Progress at the validated agent in the same run. |
| Rejected | Step Completed, outcome Rejected. Run and requirement Rejected, no successor. |
| Cancelled | Waiting step, run and requirement Cancelled. No human decision identity or timestamp. |

All four resolutions are terminal for that approval. Human decisions stamp the Salesforce user and server time. Rejection and changes require trimmed feedback. The service limits comments to 32,768 characters and screens common credential patterns. Detection is heuristic. Keep secrets out of prompts, feedback and artifacts.

### Revision integrity

Only one incoming success edge from the designated immediately preceding agent is valid for revisions. Its failure edge must end Failed. Server checks include active visible specific users, assignment strategy, target type, exact prior successful step and sequence, manifest, ordinal, snapshot cap and remaining step capacity. Enabling revisions defaults to three, range 1–10. Each permitted revision reserves two logical steps. The graph remains acyclic.

The writer removes only the target from the node-keyed outputs map. The revision carries one prior text or pinned version, initiating approval, target, gate, ordinal and feedback. AIAgentNodeHandler treats that data as untrusted, requests a full replacement and supplies the requirement and other upstream outputs. The previous output does not recursively accumulate. Successful replacement clears revision state and becomes the authoritative value for that node. A fresh gate step captures current sources and opens a new approval. Independent targets carry independent counts. History retains old steps and Files. A technical retry keeps the ordinal and sequence and increments Attempt_Number__c. Permanent or exhausted revision errors fail the run. Cancellation revokes authority to commit late results. In-flight calls can still cost money.

## Authorization and exposure

- Controllers and services use sharing and caller-mode reads. The active User record picker and publication checks constrain selection. Active status alone does not establish readiness to review. The inbox binds the logged-in ID, allowlists filters and sort choices, binds search and cursor values and returns 25 rows plus a lookahead. Pending count ignores the search. History uses last modification time and ID, including cancellations.
- The controller binds a gate to its waiting marker or historical output and checks run and step membership. The decision writer uses narrowly scoped system locks and writes after caller access and assignment checks. It verifies waiting state, execution key, node, sequence, snapshot and assignee. Cancellation requires run and requirement edit access. The separate standalone service path for non-gate steps does not advance orchestration.
- AgentOps_Access grants approval read only, with no View All or Modify All. Validation locks closed updates and requires initial Pending, matching parents and coherent decisions. Run, step, requirement and workflow triggers restrict direct execution edits. There is no approval delete trigger. Additional profile or permission grants giving approval edit/delete could circumvent service-only writes or destroy history. Audit effective access before rollout. Privileged deletion and reassignment are outside normal user guarantees.
- A different assignee gets an approval read share only. Private run, gate, contributing steps and Files require independent access. The assignedReviewer integration test explicitly supplies run and gate shares. Verify the actual reviewer can see the required result and cannot see unrelated work. Review the contents of run-linked Files and readable run fields before sharing a run. Manual shares can disappear on owner change. A deactivated reviewer or lost access can leave a gate waiting until access is restored or the run is cancelled.
- Deliverable reads check the exact approval, manifest, completed upstream agent and same run, then use user-mode File visibility and the pinned ContentVersion. Older runs without manifests fall back to prior sequence. Review renders escaped text, with formatted JSON and a version-specific download. Run Monitoring's general File preview can show a newer document version. Use the review download for evidence. No claim is made that every Creative profile or sharing rule was tested.

## Concurrency, continuation and notifications

Creation locks the run, checks step membership and uses a unique run/step/attempt key. Matching replay can return the existing record before dispatch. Conflicting data or an ineligible run fails. Decisions lock run then approval then gate step, re-read assignment and status and wrap the decision, routing and immediate enqueue in a savepoint. A failed route rolls back the decision. An identical decision and feedback can return the original result. Conflicting submissions fail. Cancellation and recovery also take the run lock. If cancellation wins, stale approval cannot resume it. If approval wins, cancellation may affect later work and cannot erase the committed decision.

Dispatch markers, job ID, sequence, token and execution key constrain duplicate workers. The executor rechecks ownership after the callout. Failed or stale jobs cannot safely imply a provider never received a request. Reconciliation can replace a lost dispatch once and fails uncertain agent work instead of deliberately replaying it. Sequential replays and mock failures support these observations. True lock contention, interleaved cancellation, duplicate worker delivery, platform failures and exactly-once external execution remain unproven.

The same creator can enqueue immediately. A different reviewer commits due work for the existing scheduler, avoiding agent work under reviewer credentials. The continuation deadline resets to two hours. AIRecoveryService scans at most ten In Progress candidates, including due, stale, cancelled-by-flag or expired work. Waiting, Rejected and Cancelled runs are excluded. Active jobs are checked before replacement. Queue limits and stack depth are checked before chaining. Capacity exhaustion can leave due work for a later sweep. Verify scheduler owner visibility, edit rights, Files and credential access. Backlogs, missing access, a missing due timestamp with no claim, or a broken waiting marker can strand work or lead to timeout. Investigate via Apex Jobs, logs and records. Do not force a status or replay an uncertain call.

AIApprovalNotification queues after a new insert and read-back, rechecks Pending and sends to the persisted reviewer only. AgentOps_Approval_Required enables desktop and mobile. The message contains record numbers and optional revision number. The standard navigation tab Run_Monitoring receives c__runId and c__stepId. The link confers no privileges. Rollback discards queued work. Replay and waiting recovery do not intentionally resend. Capacity and catchable send failures are logged separately. Delivery can race decisions and has no durable receipt, retry or exactly-once guarantee. My Approvals remains the fallback. The tab refreshes on entry, explicit refresh and local Lightning message events. Other sessions need refresh.

## Performance, defects and residual risks

- **Fixed, medium.** A same-run notification link could clear the selected attempt while leaving the last agent artifact displayed and break error rendering when lookup failed. The new Jest case failed before correction. Run Monitoring clears both, ignores late inspection results during navigation and releases the failed link on explicit attempt selection. The test verifies the denial, absence of stale text and successful reselection.
- **Medium, operational.** Cross-user access and scheduler ownership need the checks above. No automatic parent or File sharing was added. Treat a failed authorization or data isolation check as a release blocker.
- **Medium, scale.** Recovery invokes queries and DML per candidate inside its bounded loop. Ten expensive branches can still pressure transaction limits. Prompt assembly can query a version per File-backed output. Approval source history scans earlier completed agent steps without a SOQL LIMIT before manifest filtering. Large runs need load tests, bulk reads and bounded history retrieval before scale-up. Inbox pages avoid loading review bodies. Run detail pages use 100 attempts and visible waiting runs poll at 60 seconds with backoff elsewhere. No inbox timer.
- **Medium, size.** Revision workflows allow 150 agents, review JSON 8,192 characters and 20 document references. Older or omitted Files may be unavailable in review. Prior text including revision input is bounded at 200,000 characters, final prompt at 400,000 and stored content at 500,000. Outputs above 32,000 and contexts above 120,000 move to Files. Serialization, separate attempt prompts and new context Files still cost storage, CPU and heap. Token budgets can stop a run earlier. No worst-case load measurement was performed.
- **Low, delivery and tooling.** Notification receipts, retry diagnostics and Jest version alignment remain deferred. No confirmed critical bypass or failed required regression remains. Scanner warnings require triage and do not establish exploitability.

## Deployment, tests and analysis

- Matched agentops-dev to Creative 00D4x000004zpcrEAA using the prior deployment record and CLI org ID. Salesforce DX project deploy start targeted only force-app/main/default/lwc/aiRunWorkspace. Deployment 0Afaj00000wRqkHCAS succeeded, one component and zero component errors. No scheduler pause, extra job, business data edit, live provider call or other org deployment.
- CronTrigger before and after returned AgentOps workflow reconciliation 08eaj00001K2Sp1AAF, WAITING, hourly `0 0 * * * ?`, next fire 2026-12-28 01:00 UTC. Creative also returned the custom notification type and Send Custom Notifications on AgentOps_Access. This verifies configuration, not actual delivery.
- Creative run 707aj00001dSYhr passed 113/113 with zero skipped or failed across all 16 repository test classes. Includes agent builder, execution and testing, playground, LLM and templates, requirements, workflow/workspace, orchestration, async, monitoring, approval model/service/integration and revision tests. Provider paths use mocks. Salesforce reported 3,172/3,532 lines, 90% test-run coverage and 27% org-wide. Class coverage was 88% AIApprovalService, 86% AIApprovalController, 95% AIApprovalNodeHandler, 85% AIApprovalNotification, 96% AIWorkflowValidator, 97% AIOrchestrationEngine, 84% AIWorkflowDispatcher, 90% AIRunService, 90% AIRecoveryService and 100% AIRecoveryScheduler.
- Post-deployment run 707aj00001dTJq4 passed 38/38, zero failed or skipped, repeating AIRunMonitoringTest, AIApprovalIntegrationTest, AIApprovalServiceTest and AIRevisionTest. Do not add these to the unique test count.
- Jest baseline 72/72. Final `npm run test:unit -- -- --runInBand --coverage --coverageReporters=text-summary --collectCoverageFrom="force-app/main/default/lwc/*/*.js"` passed 73/73 in eight suites. Statements 88.94%, branches 80.99%, functions 94.58%, lines 91.18%. Explicit selection corrected the initial empty coverage report. Installed Jest reports expected API 60.0 versus project 67.0 but exits successfully. No project API downgrade.
- ESLint and Git whitespace checks passed. Salesforce Code Analyzer 5.17.0 PMD over classes returned 1,857 findings across production and tests, 15 high (eight eager describes and seven empty catches), 1,451 moderate and 391 low. This is a repository scan, not a count of new defects. One additional severity-one engine initialization error concerned missing Python 3.10+ for Flow. No Flow scan is claimed. PMD results require follow-up, especially complexity, access checks and exception handling.

### Files changed in 4.8

- force-app/main/default/lwc/aiRunWorkspace/aiRunWorkspace.js
- force-app/main/default/lwc/aiRunWorkspace/__tests__/monitor.test.js
- docs/SPRINT_4_REVIEW.md (new)
- docs/ARCHITECTURE.md
- docs/IMPLEMENTATION_PLAN.md
- docs/IMPLEMENTATION_STATUS.md

## Manual acceptance runbook — all scenarios pending

### Prepare Creative

1. Use Lightning desktop in Creative. Choose an initiator A with AgentOps_Access, access to the agents and provider, and edit rights on the test requirement and run. Use an authorized workflow manager with the additional manager set for building and publishing. If different, share the workflow and agents with A through existing record access. Use a separate standard reviewer B for F. Check Setup → Scheduled Jobs and Apex Jobs for the reconciliation job and owner. Confirm Setup → Notification Builder → Custom Notifications and Notification Delivery Settings for AgentOps Approval Required, desktop delivery and personal notification preferences. Check mobile separately if enabled.
2. All five agents returned active with Text output in Creative. Reuse them. If a name is missing, first check visibility. For a genuinely missing record use Agent Builder to create it with the key below, matching role, active, Text, the same working OpenAI provider and model as a core agent, an output budget of 2,000 tokens if supported, no schema and no tools. Copy the corresponding system prompt and user template from the [core definitions](../scripts/apex/seedCoreAgents.apex) into the UI. Keep the requirement and previous outputs as data. The [agent guide](core-agents.md) explains the templates. Do not run external tools, write repositories, deploy generated code or execute generated tests.
3. Use synthetic input only. Manual runs and revisions may incur provider charges. Record the baseline pending total in My Approvals. For every case retain the workflow family/version, requirement, run, step sequence and attempt IDs, approval numbers, reviewer, timestamps, notification evidence and observed result. Use fresh requirements and keep the records.

### Build the acceptance workflow

In AgentOps → Workflow Configuration → New workflow enter **Sprint 4 Review**, a fresh Workflow family key such as **SPRINT4_REVIEW**, Maximum steps **20**, Maximum retries **2**. The successful route has ten logical steps including start and end. Four allowed revisions reserve eight more. Under Nodes select New node type and Add node for every row. Enter Node ID and Label, choose Active agent by name for each agent and select the indicated terminal outcomes. Add all nodes before linking them. The start must be the entry. Set success, failure and On approved using the IDs below.

| ID | Type and label | Agent key or terminal outcome | Success or approved | Failure |
| --- | --- | --- | --- | --- |
| start | Start | | ba | |
| ba | Agent · Business Analyst | business_analyst | requirements_gate | failed |
| requirements_gate | Human Approval · Requirements Approval | | architect | |
| architect | Agent · Solution Architect | solution_architect | design_gate | failed |
| design_gate | Human Approval · Design Approval | | develop | |
| develop | Agent · Developer | developer | qa | failed |
| qa | Agent · QA Engineer | qa_engineer | reviewer | failed |
| reviewer | Agent · Code Reviewer | code_reviewer | final_gate | failed |
| final_gate | Human Approval · Final Approval | | completed | |
| completed | End · Completed | Completed | | |
| failed | End · Failed | Failed | | |

For each Human Approval choose **Run Initiator** and enter these review instructions.

- Requirements Approval — “Check the renewal rules, rejection reasons and acceptance criteria.” Enable Allow Revisions, select Business Analyst as Revision target and enter Maximum revisions 2.
- Design Approval — “Check the approved requirements, locking strategy and audit design.” Enable Allow Revisions, select Solution Architect and enter 2.
- Final Approval — “Review the proposed implementation, QA scenarios and code review findings.” Leave Allow Revisions off with no target or cap.

Inspect Preview. Save draft, reload the workspace and reopen the draft. Compare labels, agents, all routes, assignment, instructions and both limits. As a negative check temporarily set Maximum steps to 17, save and Validate. Expect a path error and blocked publication. Restore 20 and save. Confirm Validate succeeds, Publish and confirm activation. Check the version is read-only and offered to A. No JSON editing is necessary.

### Execute and check records

Open AgentOps → Requirements → New requirement. Give each case a distinct name. Enter “Design a library renewal workflow. Allow one renewal unless another member has a reservation. Explain each denial and audit every decision. Provide proposed changes and test cases as text only. Do not run tools or modify external systems.” Select Sprint 4 Review under Published workflow, Save Draft, Submit & Run and confirm once. Open the returned run in Run Monitoring. Use Refresh when switching sessions.

At each pause check the timeline and My Approvals → Pending. Open the approval number and the matching bell link separately. Both should land on the same run and exact gate. Inspect instructions, reviewer, selected deliverable and source choices. For File output compare the pinned download with that step. Check one intended notification per new attempt, no sensitive text, and count baseline plus one for that reviewer when no other work changed. Search by run and approval number, try an unmatched term, clear and search again. If more than 25 results are available use Next and Previous. Check loading, empty and error states. Use History after decisions. Confirm each action in its dialog. Dismissing confirmation must leave records unchanged.

Verify through Run Monitoring and My Approvals or use Developer Console → Query Editor with Tooling API unchecked. Substitute the actual IDs, use read-only queries and compare before and after each decision. Use a user authorized for those records.

```sql
SELECT Id, Workflow__c, Requirement__c, Status__c, Current_Node_Key__c,
       Active_Execution_Key__c, Completed_Steps__c, Next_Execution_At__c,
       Execution_Deadline__c, Cancellation_Requested__c, Total_Tokens__c
FROM AI_Run__c WHERE Id = 'RUN_ID'

SELECT Id, Node_Key__c, Sequence__c, Attempt_Number__c, Execution_Key__c,
       Status__c, Outcome__c, Completed_At__c
FROM AI_Step_Run__c WHERE Run__c = 'RUN_ID'
ORDER BY Sequence__c, Attempt_Number__c

SELECT Id, Step_Run__c, Assigned_To__c, Requested_At__c, Status__c,
       Decision_By__c, Decision_At__c, Comments__c
FROM AI_Approval__c WHERE Run__c = 'RUN_ID' ORDER BY Requested_At__c, Id

SELECT Id, Status__c FROM AI_Requirement__c WHERE Id = 'REQUIREMENT_ID'
```

At rest expect one Pending approval, run and step Waiting for Approval, marker `approval:<approval ID>`, current gate key, null deadline and next execution, no downstream step and requirement In Progress. After each decision compare with the lifecycle table. Completed, Rejected and Cancelled runs should have no active claim or next execution. Count logical steps by sequence, distinguishing retry rows. Never edit protected fields.

### A — Happy path

Approve Requirements, then Design, then Final on a fresh run. Before each approval check that Architect, Developer and Completed respectively have not started. The first two reviews show 0 of 2 and Final has no Request Changes. Expect three Approved rows, each stamped by A, five successful agent executions, ten logical steps, Completed run and requirement, and no remaining pending row. Old links are read-only.

### B — Independent revision loops

At Requirements try empty Request Changes, expect inline validation and no write. Enter “Add acceptance criterion BA-R1 for a hold placed during renewal.” Confirm once. Verify the old row is Changes Requested, the BA revision input contains feedback and prior output, and the new review is 1 of 2 on the same run. Approve it. Inspect Architect input for the replacement BA result. Design starts at 0 of 2. Request “Specify locking order DESIGN-R1.” At 1 of 2 request “Add rollback test DESIGN-R2.” Inspect each revision input and output, then approve 2 of 2 and Final. Expect two BA and three Architect logical executions, one each for the remaining agents, six approvals (three Changes Requested, three Approved), 16 completed logical steps. Compare Developer input with the final design, with no superseded design entry. Reopen earlier links and verify their own outputs, comments and versions. A missing model-generated marker alone is inconclusive. Compare actual stored text.

### C — Rejection

Approve Requirements. At Design try blank rejection, then enter “Missing concurrency controls” and Reject. Expect Approved then Rejected, Design step Completed with outcome Rejected, run and requirement Rejected, zero pending and no Developer, QA, reviewer or Final. Refresh a second tab opened before rejection. A stale approval must not resume the run.

### D — Cancellation

At Requirements keep the review open in a second tab. In Run Monitoring choose Cancel run and confirm. Expect Cancelled run, requirement, gate and approval, no decision user/time, no Architect and removal from Pending. Reopen the alert and verify read-only state. On another fresh run request a revision and cancel during it if possible. Expect the earlier Changes Requested row to survive, no progression after cancellation and any already-open replacement gate to be cancelled.

### E — Limit and replay

Request “Add eligibility examples” and then “Add negative examples” on successive Requirements attempts. Check 0, 1, 2 of 2, two closed Changes Requested rows and a distinct third Pending row with zero remaining. Request Changes is absent or unavailable. Approve and Reject remain available. Approve and finish the run. Repeat with Reject and a reason to verify the alternative terminal state. In two tabs try the same feedback twice on one pending attempt, then conflicting decisions on another fresh attempt. Expect one committed outcome and at most one successor per attempt. A lock error or stale conflict requires a refresh. The Apex successive test also checks server refusal at the cap.

### F — Different reviewer

Create new version from the published workflow. Set Design to Specific User, find active B in the Salesforce picker, retain the cap, save, reopen, validate and publish. Start as A and approve Requirements. Verify the Design assignment and notification go to B. A can inspect as authorized but cannot decide or retrieve B's assignment in either inbox view. With separate browser sessions check access before and after authorized sharing. An inaccessible run or source must not expose content.

Use existing record Sharing controls or established owner-managed shares to give B read access only to the test run, gate, relevant completed source steps and necessary related workflow/requirement records. Check Files → Share for required viewer access and verify unrelated private artifacts remain inaccessible. Approval read sharing is automatic. If the sharing controls are unavailable, record the blocker and involve the record owner. Do not grant blanket access. Repeat for new private attempts. B opens the exact review, checks output and download, requests a revision and approves its replacement. Verify B's decision stamps and history. Cross-user work may remain In Progress with a due timestamp until reconciliation. Confirm only one revision and one Developer start. Finish as A. Repeat with a restricted viewer and a mismatched run/step URL, expecting no unauthorized content or controls.

### G — Recovery

Use the original settings in a separate family or restore them via a new version. Record a pending gate's IDs, token total, step count, marker and bell count. Leave it through a successful hourly reconciliation. Confirm the job executed in Setup → Apex Jobs and remains scheduled. Refresh and compare unchanged values, no new agent or approval and no repeat notification. Approve once and verify exactly one successor. For F observe the due target and timestamp after B's request and approval, then check scheduler pickup, same run and one logical target execution each. If work stays due, inspect owner access, logs and deadline. Do not pause the job or force record states.

### H — Version isolation

Start a base run and pause at Requirements. Record its workflow ID. Create new version, change Requirements instructions to “Version two review” and cap to 1. Save, validate and publish. Refresh the old gate and request two revisions on it. It must retain its old ID, instructions, reviewer, route and cap 2. A fresh requirement must use the new version and block a second revision after one. Approve both through completion and verify separate histories.

### I — Backward compatibility

Choose an existing published workflow whose Preview contains no Human Approval. Record the expected success path and version. Submit a new synthetic requirement with it. Verify the original path and outputs, Completed requirement and run on success, zero approval rows, no waiting gate or approval alert and unchanged pending count. If none exists, record this case as blocked for an existing workflow. A separately published start → Business Analyst → Completed control with failure → Failed can supplement the check.

## Exit criteria before Sprint 5

Attach A–I evidence, including real notification delivery, restricted-user Files, cross-user recovery and two-session races. Resolve any access failure or duplicate progression before sign-off. Reconcile the missing project object and manager grant with the architecture owner, assess org coverage and scanner findings, align the Jest toolchain and size-test large histories before increasing scale. Reassess readiness after these checks. No Sprint 5 changes are included.
