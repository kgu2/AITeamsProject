# Approval attempts · Steps 4.1 and 4.2

Creative (00D4x000004zpcrEAA) returned no EntityDefinition for AI_Approval__c before deployment. The Sprint 3 repository also reserved it for future work. This step introduces only that object. Run__c follows AI_Step_Run__c.Run__c naming.

Each gate attempt starts Pending. Approved, Rejected, Changes Requested and Cancelled close it permanently. Store a new revision under a fresh key. The key is unique across the object, case insensitive and required by validation. Include run, gate and revision identity and reuse it on retries of the same request. The parent links and request time are immutable. Restricted deletion on each parent protects linked history. The existing step trigger protects managed steps from direct reparenting. Approval validation checks membership when saving an approval, so future service writes must also preserve that relationship.

## Access and Step 4.2

Private internal and external sharing applies. AgentOps_Access grants read only, including review fields and implicitly accessible required fields. The technical key has no grant. Existing manager rights are unchanged. Permissions are additive. Check profiles and other grants for write or delete rights. Validation locks updates, but privileged deletion is outside that protection.

AIApprovalService is Apex only. The service creates a manual read share for a different reviewer. The creator owns the approval. No parent or File permissions change. Provision AgentOps_Access and read access to both run and step before assignment. An active reviewer without those rights may see the review but cannot decide. Plan for manual share loss on ownership transfer and review access if reassignment is introduced. Assignment is checked again under lock. Broad visibility never qualifies a substitute decision maker.

## Service contract

Pass AIApprovalService.Request to createApproval. Supply runId, stepRunId, approverId, a positive attempt ordinal and instructions up to 8,192 characters. The run must be In Progress, within its deadline and free of cancellation requests. Creation and cancelApproval require AIRunService.requireWrite. The service assumes a distinct step per gate. Only trusted orchestration code should select attempts. It must eventually enforce the active gate and revision limits.

Optional contextJson accepts a JSON object with summary text and artifactIds. Optional Request.artifactIds are merged, deduplicated and sorted. Use at most 20 visible ContentDocument IDs and 8,192 characters of serialized context. Pass review-safe text only. Credential pattern checks are defense in depth. Never copy execution state, prompts or provider payloads. File bodies are never queried. The service filters IDs against caller visibility on return. Readers of the raw approval field can see stored references, so treat the IDs themselves as shared metadata.

getApproval and getPendingApprovals return projected AI_Approval__c values in user mode, excluding the key. The inbox returns the oldest 50 pending items for the caller. Add pagination before a larger rollout. validateApprover checks assignment only. approve, reject and requestChanges return the decision with its server-generated audit fields. Exact retries compare trimmed, case-sensitive comments and actor. cancelApproval leaves any terminal attempt untouched.

Creation locks the run first. A matching run, step and ordinal must also match the original reviewer, trimmed instructions and normalized context. The unique key handles races with other writers. An invisible collision fails closed. A savepoint keeps creation and reviewer sharing atomic. Resolution checks access, locks the run then the approval, and repeats caller-mode reads before any write. A private writer handles ID-only locks and the narrowly scoped decision update for read-only reviewers. Keep this lock order in cancellation and recovery. Retry lock failures in a fresh transaction with the same request.

Apex tests exercise sequential duplicates and conflicting requests. They cannot reliably stage independent transactions contending on a row. In an isolated integration fixture, race two identical creates, then race approval against rejection or cancellation. Verify one ID, one final state and an unchanged first decision after replay. Lock timeouts and duplicate-insert races remain unmeasured.

## Later orchestration

The current acyclic JSON graph supports start, agent, decision and end. Extend parser, validator and registry together before publishing gates or bounded revision paths. Runs have In Progress, Completed, Failed and Cancelled. Steps have Queued, Completed, Failed and Cancelled. No status changes ship here.

Keep the run In Progress to retain AIRunTrigger's active requirement lock. Plan a Waiting for Approval step status with an explicit run-level wait marker. Queued implies dispatchable work. Update AIRunService, AIWorkflowDispatcher, AIRecoveryService sweep and direct reconciliation, finalizer paths and retry scheduling before enabling waits. Suspend execution deadlines and stale-job handling during review, without consuming retry budget. Resume once under lock with a refreshed deadline. Keep cancellation reachable through AICancellationService and atomically cancel pending attempts before ending the run. Review AIRunMonitoringService, requirement and run workspaces and timeline rendering for polling, cancellation and retry controls.

## Verification

1. In Creative Setup inspect AI Approval fields, seven active rules, private sharing and the four layout sections. Check effective AgentOps_Access permissions using a non-admin profile.
2. Run AIApprovalTest in Apex Test Execution. Fixtures roll back. Check request integrity, duplicate keys, cancellation, revisions and immutable human decisions.
3. Run the local Apex suite and confirm the recovery schedule remains in place. Existing workflows should still reject approval nodes. No live approval record or provider call is needed.
4. From the repository root run these Anonymous Apex checks against Creative. The inbox check reads only. The lifecycle check requires the published SOFTWARE_DEVELOPMENT sample, executes its start node once and rolls back the synthetic records. Auto-number gaps are possible.

```powershell
sf apex run -o agentops-dev -f scripts/apex/verifyApprovalInbox.apex
sf apex run -o agentops-dev -f scripts/apex/verifyApprovalLifecycle.apex
```
