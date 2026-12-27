# Approval attempts · Step 4.1

Creative (00D4x000004zpcrEAA) returned no EntityDefinition for AI_Approval__c before deployment. The Sprint 3 repository also reserved it for future work. This step introduces only that object. Run__c follows AI_Step_Run__c.Run__c naming.

Each gate attempt starts Pending. Approved, Rejected, Changes Requested and Cancelled close it permanently. Store a new revision under a fresh key. The key is unique across the object, case insensitive and required by validation. Include run, gate and revision identity and reuse it on retries of the same request. The parent links and request time are immutable. Restricted deletion on each parent protects linked history. The existing step trigger protects managed steps from direct reparenting. Approval validation checks membership when saving an approval, so future service writes must also preserve that relationship.

## Access and Step 4.2

Private internal and external sharing applies. AgentOps_Access grants read only, including review fields and implicitly accessible required fields. The technical key has no grant. Existing manager rights are unchanged. Permissions are additive. Check profiles and other grants for write or delete rights. Validation locks updates, but privileged deletion is outside that protection.

Assignment alone grants no visibility. Plan explicit read sharing for the reviewer, check parent visibility and authorize file access independently. Account for owner and hierarchy visibility. In Step 4.2 verify caller access, assignment and active reviewer eligibility, lock the current attempt, recheck Pending and derive actor and time on the server. Limit privileged writes to authorized operations. Validate context shape and size, reference Salesforce Files, and omit sensitive payloads. Verify the original request on key collision. Require a valid gate and revision before issuing a fresh key. No automatic sharing or service is installed here.

## Later orchestration

The current acyclic JSON graph supports start, agent, decision and end. Extend parser, validator and registry together before publishing gates or bounded revision paths. Runs have In Progress, Completed, Failed and Cancelled. Steps have Queued, Completed, Failed and Cancelled. No status changes ship here.

Keep the run In Progress to retain AIRunTrigger's active requirement lock. Plan a Waiting for Approval step status with an explicit run-level wait marker. Queued implies dispatchable work. Update AIRunService, AIWorkflowDispatcher, AIRecoveryService sweep and direct reconciliation, finalizer paths and retry scheduling before enabling waits. Suspend execution deadlines and stale-job handling during review, without consuming retry budget. Resume once under lock with a refreshed deadline. Keep cancellation reachable through AICancellationService and atomically cancel pending attempts before ending the run. Review AIRunMonitoringService, requirement and run workspaces and timeline rendering for polling, cancellation and retry controls.

## Verification

1. In Creative Setup inspect AI Approval fields, seven active rules, private sharing and the four layout sections. Check effective AgentOps_Access permissions using a non-admin profile.
2. Run AIApprovalTest in Apex Test Execution. Fixtures roll back. Check request integrity, duplicate keys, cancellation, revisions and immutable human decisions.
3. Run the local Apex suite and confirm the recovery schedule remains in place. Existing workflows should still reject approval nodes. No live approval record or provider call is needed.
