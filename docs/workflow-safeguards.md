# Step 5.8 workflow safeguards

## Gap analysis before edits

| Capability | Classification | Evidence and decision |
| --- | --- | --- |
| Published versions and snapshots | Already implemented and verified | AIWorkflowService and workflow trigger protect published history. AIRunService validates the active version, captures graph and agents, and AIExecutionContext.load reads snapshots. Preserve this design. |
| Graph and source validation | Implemented but requires hardening | AIWorkflowParser and AIWorkflowValidator enforce unique IDs, types, transitions, reachability, acyclicity, budgets and successful source paths. Reject case collisions in ID lookups and incompatible context selections. Improve diagnostics and editor filters. |
| Agent output and repository context | Implemented but requires hardening | AgentExecutionService and tool grants validate formats. Resolve the project earlier for publication workflows. |
| Artifact binding and review | Partially implemented | AIGitPublication seals a File version and hash. AIAgentNodeHandler passes prior outputs, but individual assessment attempts lack their input version relationship. |
| Revision and stale outputs | Already implemented and verified | AIApprovalService checks manifest, order and limits, removes only the contiguous revision path and preserves rows. Add historical status in inspection. |
| Approval and mutation authorization | Implemented but requires hardening | Existing reviewer, project, protected approval, job, ref and comparison checks are authoritative. Tighten workflow actor, approval step and publication identity checks. |
| Checkpoints and failure recovery | Partially implemented | AIWorkflowDispatcher rotates claim tokens. Transient PR retries and reconciliation exist. Interrupted publication phases and a denied PR after successful publication need focused recovery. |
| Operator PR retry | Missing | A failed terminal run currently requires resubmission. Limit recovery to its last failed PR and original approval. |
| Cancellation | Implemented but requires hardening | Ownership loss stops advancement. Preserve confirmed late receipts without reactivating the run. |
| Salesforce access | Implemented but requires hardening | Sharing, caller-mode access, record checks, workflow management permission and trigger guards exist. Recheck before mutations and constrain retry. |
| Monitoring | Partially implemented | Run version, attempt, tool trace, approvals and PR status exist. Add source identity, revision state, publication summary and actionable recovery messages. |
| External test execution | Not applicable | Step 5.9 only. No dispatch or test runner in this step. |

## Rules and trust boundaries

A draft may remain incomplete. Validate and Publish run the server validator and initialization requires an active published version that still passes validation. IDs cannot differ only by case, since Salesforce text lookups can match both. Preserve the exact spelling when referencing a node. The graph must be acyclic, reachable from start and able to terminate. Path cost includes configured revision cycles. Start, transition, end, agent format, grant and assignment rules still apply. The builder identifies errors and warnings separately. Source pickers use the agent catalog and connected graph, allowing partially connected actions during editing. The server is authoritative.

For each declared dependency, the validator checks for a route that bypasses the required successful source by removing its success edge and preserving failure routes. A publication requires the named approval of a GitHub Change Set. A generic design approval is insufficient. A PR requires the publication and may take up to six additional successful agent summaries. A structured change set belongs in the approval chain, never in the extra summary list. No QA or review step is mandatory. New publication runs require an editable, connected project before model work. The existing project revision is checked again when accessing GitHub.

The workflow graph, requirement and agent snapshots drive an active execution. Publishing a new draft cannot replace them. A new requirement must point to an active version. Existing approvals still resolve against the version that created the run. Reopening a historical run does not migrate it. No backfill occurs.

For successful agents, the protected step output records upstream proposal node IDs and ContentVersion IDs supplied as inputs. This proves which version was supplied, not the quality of any assessment. Reads check stored hashes for hashed Files. New workflow publication runs require completed source attempts and matching downstream input versions when a change-set approval opens. Legacy runs lack this manifest check. The approval service verifies assignment under lock and seals the exact proposal. Git writes recheck approval-step membership, completed status, assigned decision maker, project edit access, enabled project revision, cancellation, current job and artifact. Workflow writes require the same run creator, reviewer and executing user. The separate legacy publication path retains its completed-run rule. A scheduled worker using a different identity cannot assume approval rights. Use Run Initiator for the publication gate. Incoming controller IDs select records only. The shared credential never grants Salesforce authorization.

Request Changes checks the ordered successful chain and revision limit. It keeps old Files and attempts, removes only the affected current outputs and sends feedback and the prior deliverable to the selected target. Earlier work survives. Inspecting a removed or replaced attempt shows a superseded warning. The PR action compares the hashed publication File with the protected approval state including source, step, run, repository, branch, parent, tree, commit, version and digest before GitHub checks. Publication never force pushes. Changed targets require a new reviewed run. Refs can move between reads and writes, so GitHub comparison and post-write verification still matter.

## Recovery and limitations

| Failure | Behavior |
| --- | --- |
| Agent call, File save, approval or revision interrupted | Persist step, File and context in the existing transaction. Roll back failed local changes. Keep prior committed attempts. Existing retry classification applies. An uncertain model call can stop for intervention. |
| Branch request ambiguous | Check the derived branch first. An existing uncheckpointed ref is a conflict. Inspect GitHub and use a new reviewed run if ownership cannot be proven. |
| Build interrupted | Resume from the protected phase. Blob and tree writes use approved bytes and commit inputs use the saved timestamp. |
| Ref update or verification interrupted | Compare the actual head to the saved revision and parent. An already applied update resumes verification. Unexpected heads block writes. |
| Publication timeout, transport error, server error or rate limit | Reuse the same attempt and phase for up to the smaller of three and the workflow retry limit. Delays are one, two and three minutes. Persistent errors need inspection. |
| Worker lost | Existing finalizer and sweep can hand off interrupted GitHub work up to twice per run with a fresh token. An interrupted prepared PR is reconciliation-only. No new schedule. |
| PR transient failure | Use existing retry budget and backoff. Search all states by approved head and base. Ambiguous POSTs only reconcile. A definitive denied or rate-limited POST permits another create after fresh checks. |
| PR access failure after publication | Fix access and use Retry Pull Request on the latest failed attempt. No Developer rerun or new publication. The operation rechecks locked run and requirement, last attempt, identity, deadline, retry count, approval binding and current File. Only FORBIDDEN, UNAUTHORIZED, NOT_FOUND_OR_HIDDEN and PR_UNCONFIRMED_CHECK_GITHUB are eligible. The last code only permits reconciliation. |
| Cancellation | Stop scheduling. Recheck ownership before mutation. A returned branch, commit or PR receipt may be saved on the matching stopped attempt without advancing the run. A timeout or lost transaction may leave the external outcome unknown. Inspect GitHub. No automatic undo. |

Manual PR retry uses the existing attempt budget, original execution deadline and same workflow snapshot. It rolls back only the failed PR cursor, retains the prior failed row and queues the next attempt. A newer requirement run, expired deadline, zero retries, configuration drift or superseded artifact blocks recovery. A visible button is only a hint. The server repeats access checks on click. Never use requirement resubmission as a PR retry. There is no distributed transaction or exactly-once guarantee.

## Manual verification in Creative

Use [the Step 5.7 setup](github-pull-requests.md) with an authorized sandbox and a fresh path per test. Do not merge. Do not change shared credentials or branches to simulate failures. The checked-in Apex tests use HttpCalloutMock.

1. **Successful execution.** Clone the existing Full SDLC Approval Workflow (test) into a draft. Reuse Business Analyst ? Solution Architect ? Design Approval ? Developer ? QA Engineer ? Code Reviewer ? Final Approval ? Publish Approved Changes ? Create Pull Request ? Completed. Set Developer to GitHub Change Set with tree and file reads. Set Final Approval to Run Initiator, Developer source, Developer revision target and three revisions. Set the publication source to Final Approval, PR source to publication and draft on. Use 30 maximum steps and two retries for this example. Validate and publish. Record main SHA. Submit a requirement to create only docs/agentops-58.md containing test and a final newline. At Design Approval confirm scope. At Final Approval inspect both reviews and compare their input version with the approved version. Approve only authorized changes. Inspect publication and PR attempts, compare commit, approval, digest, branch, file and PR URL. Refresh status and check main stayed unchanged.
2. **Revision.** On another run request a clearer commit message at Final Approval. Confirm the same run ID and preserved design. Inspect prior Developer, QA and reviewer attempts for the superseded warning. Verify three new attempts, matching replacement IDs on both assessments and a fresh pending approval. AIGitPublicationTest.reviseDeveloperThroughReviewers covers this path.
3. **Invalid configuration.** In a disposable draft clear the change-set source while publication still points to that gate. Validate and expect a blocking error at publication. Restore it. Route an agent failure directly to publication and validate again. Expect the bypass to be blocked. Restore or discard the draft. See AIGitPullTest.dependencies and AIGitPublicationTest.approvalSource.
4. **Rejected final approval.** Reject a separate run with feedback. Confirm terminal rejection and no publication or PR attempt. See AIGitPublicationTest.pendingAndRejected.
5. **Cancellation.** Cancel a separate run while waiting at Final Approval. Confirm cancellation and no new branch. For in-flight evidence use AIGitPullTest.cancellationAfterPost and AIAsyncWorkflowTest.cancelDuringCall.
6. **Version consistency.** While a run waits for review, record its version and source IDs. Clone a draft, change a label or PR template and save. Confirm the waiting run still displays its original version. Use AIAsyncWorkflowTest.independentVersions to test publishing while active without changing a live workflow family.
7. **Publication succeeded, PR denied.** In Salesforce Setup open Apex Test Execution and run AIGitPullTest.denied and retryOnlyPR. The mock denies PR creation after verified publication. Confirm the failed run retains the original commit. Avoid breaking the shared token to simulate failure.
8. **Safe retry.** For an actual eligible failure, repair only the missing token permission. In Run Workspace open the failed Create Pull Request attempt, click Retry Pull Request and confirm once. Verify attempt two uses the same publication, branch, SHA and approval. AIGitPullTest.retryOnlyPR rejects wrong and repeated attempts. AIGitPullTest.uncertain simulates a timeout following successful creation.
9. **External changes.** Run AIGitPublicationTest.unexpectedHead, advanced and reconcile plus AIGitPullTest.refresh. Check blocked drift, no repeated update for a matching SHA and Out of Sync for changed PR refs. No live ref manipulation is needed.
10. **Non-GitHub regression.** Select a published text-only workflow and submit a small summary requirement without a project. Inspect agent output, any configured approvals and completion. Confirm no GitHub steps or PR controls. AIRevisionTest and AIAsyncWorkflowTest cover revision, retry, snapshot and cancellation compatibility.

## Implementation inventory

- Graph and configuration changes are in AIWorkflowParser, AIWorkflowValidator, AIWorkflowController and aiWorkflowNodeEditor.
- Input provenance and approval checks are in AIExecutionContext, AIApprovalNodeHandler and AIRunService.
- Mutation safeguards and recovery are in AIGitAction, AIGitPublication, AIGitPull and AIWorkflowDispatcher. AIRunService also owns the retry transaction and stopped-attempt receipt.
- AIRunController, AIRunMonitoringService and aiRunWorkspace expose authorized recovery and attempt inspection.
- Tests extend AIGitPublicationTest, AIGitPullTest, aiRunWorkspace/__tests__/monitor.test.js and aiWorkflowWorkspace/__tests__/workspace.test.js. No new object, field, permission set, job, credential or agent was added.

## Step 5.9 readiness

The existing handler registry, validated source paths, attempt ownership, delayed checkpoint handoff, recovery sweep, Files and run inspector can support a deterministic external test step. Before dispatch, establish a trusted workflow allowlist and pinned revision, least-privilege credential policy and isolated test environment. Define the correlation between dispatch and provider run ID, replay handling, cancellation and deadlines. Model waiting as a persisted checkpoint with bounded reads. Verify repository, workflow and tested SHA before mapping a provider conclusion to success or failure. Retain sanitized report Files, separately labeled from static AI reviews. No GitHub Actions call, test execution or remediation is implemented here.
