# Approval attempts, workflow gates and review · Steps 4.1–4.4

Creative (00D4x000004zpcrEAA) returned no EntityDefinition for AI_Approval__c before deployment. The Sprint 3 repository also reserved it for future work. This step introduces only that object. Run__c follows AI_Step_Run__c.Run__c naming.

Each gate attempt starts Pending. Approved, Rejected, Changes Requested and Cancelled close it permanently. Store a new revision under a fresh key. The key is unique across the object, case insensitive and required by validation. Include run, gate and revision identity and reuse it on retries of the same request. The parent links and request time are immutable. Restricted deletion on each parent protects linked history. The existing step trigger protects managed steps from direct reparenting. Approval validation checks membership when saving an approval, so future service writes must also preserve that relationship.

## Access and Step 4.2

Private internal and external sharing applies. AgentOps_Access grants read only, including review fields and implicitly accessible required fields. The technical key has no grant. Existing manager rights are unchanged. Permissions are additive. Check profiles and other grants for write or delete rights. Validation locks updates, but privileged deletion is outside that protection.

AIApprovalService is Apex only. The service creates a manual read share for a different reviewer. The creator owns the approval. No parent or File permissions change. Standalone decisions require parent access. Managed decisions require approval read access, AgentOps_Access or equivalent field access, and assignment. The private writer verifies the linked execution without exposing parent snapshots. Provision separate read access to relevant artifacts as needed. Plan for manual share loss on ownership transfer and review access if reassignment is introduced. Assignment is checked again under lock. Broad visibility never qualifies a substitute decision maker.

## Service contract

Pass AIApprovalService.Request to createApproval. Supply runId, stepRunId, approverId, a positive attempt ordinal and instructions up to 8,192 characters. The run must be In Progress, within its deadline and free of cancellation requests. Creation and cancelApproval require AIRunService.requireWrite. The service assumes a distinct step per gate. Only trusted orchestration code should select attempts. It must eventually enforce the active gate and revision limits.

Optional contextJson accepts a JSON object with summary text and artifactIds. Optional Request.artifactIds are merged, deduplicated and sorted. Use at most 20 visible ContentDocument IDs and 8,192 characters of serialized context. Pass review-safe text only. Credential pattern checks are defense in depth. Never copy execution state, prompts or provider payloads. File bodies are never queried. The service filters IDs against caller visibility on return. Readers of the raw approval field can see stored references, so treat the IDs themselves as shared metadata.

getApproval and getPendingApprovals return projected AI_Approval__c values in user mode, excluding the key. The inbox returns the oldest 50 pending items for the caller. Add pagination before a larger rollout. validateApprover checks assignment only. approve, reject and requestChanges return the decision with its server-generated audit fields. Exact retries compare trimmed, case-sensitive comments and actor. cancelApproval leaves any terminal attempt untouched.

Creation locks the run first. A matching run, step and ordinal must also match the original reviewer, trimmed instructions and normalized context. The unique key handles races with other writers. An invisible collision fails closed. A savepoint keeps creation and reviewer sharing atomic. Resolution checks access, locks the run then the approval, and repeats caller-mode reads before any write. A private writer handles ID-only locks and the narrowly scoped decision update for read-only reviewers. Keep this lock order in cancellation and recovery. Retry lock failures in a fresh transaction with the same request.

Apex tests exercise sequential duplicates and conflicting requests. They cannot reliably stage independent transactions contending on a row. In an isolated integration fixture, race two identical creates, then race approval against rejection or cancellation. Verify one ID, one final state and an unchanged first decision after replay. Lock timeouts and duplicate-insert races remain unmeasured.

## Workflow gates

See the [complete workflow](approval-workflow.json). Schema version 1 adds an approval node with a unique id, nonblank label up to 255 characters, config.instructions (up to 8,192 characters) and exactly one transition named approved. Use config.assignment = `runInitiator` for the immutable run CreatedById, or `specificUser` with config.userId set to an active Salesforce User ID. No other config keys are accepted. The validator batches reviewer lookups. Creation checks activity again. Reassigning a deactivated reviewer is outside this step. Cancel if the reviewer becomes unavailable.

The worker atomically saves the step, approval and run marker. A waiting run retains its unique requirement reservation. The requirement stays In Progress. Run and step display Waiting for Approval with no active worker, deadline or retry. The marker is approval followed by a colon and the approval ID. The service passes node names and up to 20 recent visible Salesforce File references. Inline outputs remain on the run. No new file access is granted.

The decision transaction locks run, approval and step, checks the marker, node, sequence, attempt and snapshotted assignment, then records the outcome. On a successful review the step completes and the context moves one edge. The run receives a fresh two-hour execution window. Initiator approvals dispatch immediately when queue capacity permits. Other reviewers commit work due now for the existing hourly recovery sweep, avoiding agent execution as the reviewer. Ensure the scheduled owner can read and update the run, step and requirement and access linked Files. Sweep capacity is ten candidates per pass. Monitor backlog relative to the deadline.

Rejection completes the step with outcome Rejected and ends the run and requirement as Rejected. The step output links to the authoritative approval for actor, time and comments. Cancellation ends the pending gate and run together. The first lock holder determines whether a pending approval can be decided. A later cancellation can stop an already resumed run but preserves its decision. Waiting and terminal runs never enter the recovery sweep. Test real lock contention separately in isolated transactions.

## Step 4.4 · Run Detail review

Open AgentOps → Run Monitoring and select a run. The right-hand panel automatically selects a newly waiting gate. The highlighted timeline attempt opens the review again after inspecting another step. Older gates use the approval ID on their own immutable step output. Pending gates use the run marker. AIApprovalController checks both parent links and caller access before reading or delegating to AIApprovalService. Only the assigned reviewer on a pending request sees decision actions. No create, cancel, status edit or generic resume endpoint is included in the review controller.

The review is scoped to the visible run, step and approval. AgentOps_Access includes the controller grant. A different reviewer needs read sharing for the run, gate and relevant agent attempts, as well as access to any required Salesforce Files. Enable access to the associated requirement and workflow for the existing monitor. Approval sharing alone does not grant this. Do not broaden object write access.

Completed agent attempts with a lower sequence in the same immutable execution form the upstream list. Only the selected output loads. The service filters document IDs in persisted review context. The controller also requires the exact ContentVersion from the original step output in user mode. Text and Markdown appear as escaped source and structured JSON is indented. The version-specific Salesforce download avoids opening a newer document revision. No prompts, raw agent snapshots or file bodies are copied into approvals. The original 20-file approval limit still applies.

The child has no timer. Its reviewchange event refreshes Run Detail after successful and failed decisions. While waiting, the existing monitor polls every 60 seconds when active and visible. Resumed runs return to normal polling. Decisions are confirmed by the server. A failed lock retains draft feedback while the approval remains pending.

### Verify through Lightning

1. Sign in to Creative with AgentOps_Access. Use an existing waiting demo or have an authorized workflow manager publish the sample once using the publication step below. Running the two-agent demo can incur provider charges. Use synthetic data.
2. In AgentOps → Requirements choose New requirement. Enter a name, a synthetic business requirement and acceptance criteria. Select Approval Demo 4.3 in Published workflow. Save Draft, choose Submit & Run and confirm. Open the returned run or choose it under Run Monitoring. For an existing run, filter by Waiting for Approval and select the run number.
3. Wait for ba to finish. Verify the highlighted review step, run and attempt numbers, reviewer, instructions and request time. Choose an upstream agent attempt. Compare its output with the same timeline entry. Return to the gate. For a file-backed output, verify the reviewed version, including after a later version is uploaded. Verify a user without File access cannot retrieve the content.
4. Leave comments empty and choose Reject. Verify that inline validation prevents submission. Enter a reason, open the confirmation and dismiss it. Verify the approval remains pending. Choose Approve with or without comments and confirm once. Verify that the controls disable during submission, the success notification acknowledges continuation and the timeline resumes without a browser reload. Reopen the completed gate and check its read-only actor, time and comments.
5. On a fresh demo run, enter feedback and confirm Reject. Verify Rejected, no architect execution and preserved feedback. On a third run, select Cancel run while waiting. Verify the approval is read-only and cancelled.
6. With a second user who has appropriate read access but is not assigned, verify the actions are absent. Open the same pending approval in two tabs as the reviewer. Resolve it in one, then try the opposite decision in the stale tab. Expect a conflict and refreshed history. With multiple gates select each attempt and check that the approval identity, deliverables and comments follow the selection. No Request Changes action is available.
7. Test a specific-user gate with separate reviewer access. Allow the existing hourly reconciliation sweep to pick up accepted cross-user continuations. Confirm the monitor stops refreshing on terminal status or leaving the tab.

### Step 4.5 boundary

Retain the managed Changes Requested guard until explicit revision edges, bounded budgets, fresh execution identities and preserved prior outputs are supported. When revisiting a node becomes possible, persist an explicit input manifest of contributing attempt IDs and file versions for each gate. Extend the controller action allowlist and confirmation UI only when server-side revision routing exists.

## Verification

1. In Creative Setup inspect AI Approval fields, seven active rules, private sharing and the four layout sections. Check effective AgentOps_Access permissions using a non-admin profile.
2. Run AIApprovalTest in Apex Test Execution. Fixtures roll back. Check request integrity, duplicate keys, cancellation, revisions and immutable human decisions.
3. Run the local Apex suite and confirm the recovery schedule remains in place. Run AIApprovalIntegrationTest for gated workflows and AIAsyncWorkflowTest for legacy execution. No live approval record or provider call is needed.
4. From the repository root run these Anonymous Apex checks against Creative. The inbox check reads only. The lifecycle check requires the published SOFTWARE_DEVELOPMENT sample, executes its start node once and rolls back the synthetic records. Auto-number gaps are possible.

```powershell
sf apex run -o agentops-dev -f scripts/apex/verifyApprovalInbox.apex
sf apex run -o agentops-dev -f scripts/apex/verifyApprovalLifecycle.apex
```

## Manual gated demo in Creative

These scripts check the Creative org ID. Use an AgentOps_Access user who can run Anonymous Apex, manage workflows and see both active agents (business_analyst and solution_architect). Configure the existing provider and Named Credential first. Publishing creates a separate family. Live starts and approvals can incur provider charges. Demo records remain in history.

1. Inspect [the full JSON](approval-workflow.json). The publication script embeds that definition. It creates a draft in APPROVAL_DEMO43 with developer key APPROVAL_DEMO43_V1, validates it and publishes through AIWorkflowService. Run it once. If the family exists, inspect it before reuse. Skip publication for a matching published version. Keep the visual builder away from this definition until it supports gates.

   ```powershell
   sf apex run -o agentops-dev -f scripts/apex/publishApprovalDemo.apex
   ```

2. Start one synthetic requirement as the intended reviewer. Save the returned run ID.

   ```powershell
   sf apex run -o agentops-dev -f scripts/apex/startApprovalDemo.apex
   ```

3. In Run Monitoring open that run. Wait for start and ba to finish. Review the BA output and verify review is Waiting for Approval, architect has no attempt and token totals stay unchanged. Refresh or reopen the run. The same pending request should remain. The following script checks the current user's inbox.

   ```powershell
   sf apex run -o agentops-dev -f scripts/apex/verifyApprovalInbox.apex
   ```

4. Choose **one** command per run. Each script selects exactly one waiting review owned by the current initiator in this demo version. The comments are synthetic. Repeat steps 2–4 with a new requirement for each remaining path.

   ```powershell
   sf apex run -o agentops-dev -f scripts/apex/approveDemo.apex
   ```

   Expect one completed review, one architect attempt and the completed end node on provider success. Verify there is still only one BA step.

   ```powershell
   sf apex run -o agentops-dev -f scripts/apex/rejectDemo.apex
   ```

   Expect Rejected on the run and requirement. Inspect the approval comments. The BA result remains available and architect never starts.

   ```powershell
   sf apex run -o agentops-dev -f scripts/apex/cancelDemo.apex
   ```

   Expect Cancelled on the approval, waiting step, run and requirement. Confirm no new work after the next reconciliation. The decision scripts refuse to select closed attempts.

5. For a second reviewer use a separate workflow family, set assignment to specificUser and add userId inside config. Publish through the same draft, validate and publish process. Grant appropriate review and artifact visibility. Sign in as that reviewer and use AIApprovalService.approve with the specific pending approval ID. The sample decision scripts intentionally target the initiator-only demo. Check that scheduled recovery picks up the committed continuation.
