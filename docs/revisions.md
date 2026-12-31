# Agent revisions · Step 4.5

Workflows with QA gates or several possible targets can use [feedback routing](sprint-7.md#step-76--agent-feedback-and-revision-loops) instead. An approval uses either `allowRevision` or `feedbackTargets`.

## Configuration

[Complete schema version 1 example](revision-workflow.json) · [Creative publication script](../scripts/apex/publishRevisionDemo.apex)

Add these keys inside the approval node's config. Retain the normal assignment, instructions and single approved edge.

| Key | Behavior |
| --- | --- |
| allowRevision | Boolean. Omission or false disables the action. Omit both other keys when disabled. |
| revisionTargetNodeId | Case-sensitive ID of an upstream agent. Follow its success edges through a single chain of agents to the gate. Each subsequent agent and the gate must have only one incoming edge. Each replayed agent must route failure to a Failed end. |
| maxRevisions | Integer from 1 through 10. Defaults to 3 when enabled. |

The graph remains acyclic. The engine can re-enter the target and repeat all intervening agents before opening the next approval. Each permitted revision reserves the number of replayed agents plus one step for the new approval. For Developer → QA → Code Reviewer → Final Approval that costs four steps per revision. The example needs ten steps and sets Max Steps to twelve. The extra approval context includes up to 150 source step IDs per revision workflow to fit the existing 8,192-character context limit. It retains up to 20 file references with the target first. Technical retries use the workflow's existing Max Retries.

## Execution and history

The service checks assignment and Pending under the existing run, approval and step locks. It verifies the snapshotted node, configured target, ordered sequence of successful steps in the approval manifest, reviewed output, revision number and limit. A savepoint covers Changes Requested, feedback, run and gate updates and dispatch. Failure rolls back the decision. Replaying the same request preserves the original decision. Different feedback conflicts. At the cap the gate stays pending until approved, rejected or cancelled.

A revision retains the selected output and its exact text or ContentVersion reference in the revision request. It removes the target and all later agent outputs on that path from active context. Earlier approvals and completed attempts remain intact. Each later agent runs again with fresh inputs. It carries the initiating approval ID, prior step ID, reviewer feedback, gate, target and ordinal. The agent receives the original requirement and configuration, other upstream outputs and a separate untrusted revision payload. The fixed instruction requests a full replacement in the original format. The existing token budget and provider validation still apply. Approval of the new output advances from the same gate, with only the latest output for that node available downstream.

Each logical execution gets a new sequence. Revision agent execution keys append the human ordinal. Attempt_Number__c continues to count technical attempts within a sequence. The initiating approval ID is recorded on the revision result. The replacement's ordinal is scoped to the unique agent and gate pair. Successful revision opens a new step and pending approval. The former approval, step outputs and exact File versions remain available. The Review panel and output endpoint restrict selection to the captured contributing step IDs. Existing non-revision approvals without a manifest retain sequence-based access.

A retry retains the same ordinal and previous deliverable. Exhausted or permanent revision failures end the run as Failed. Cancellation preserves completed work and revokes the active execution. Waiting approvals remain outside recovery. A different reviewer commits due work for the existing hourly reconciliation job. Confirm that its owner has access to the run and referenced Files. No new job, object, permission or field is required.

## Verify in Creative

1. Confirm that agentops-dev is Creative, ID 00D4x000004zpcrEAA. As a workflow manager with AgentOps_Access, check that business_analyst, solution_architect and developer are active, visible and configured for the provider. Review the JSON linked above. The script creates a separate REVISION_DEMO45_V1 draft, validates and publishes it through AIWorkflowService. It refuses to overwrite an existing family. Do not edit the gate through the visual builder.
2. From the repository root run the following once. For a matching published version, skip this command.

   ```powershell
   sf apex run -o agentops-dev -f scripts/apex/publishRevisionDemo.apex
   ```

3. In AgentOps → Requirements choose New requirement. Name it “Design revision exercise”. Ask for a library renewal flow with one renewal allowed unless another member has reserved the book. Require a clear rejection reason and audit history. Choose Design Revision Demo 4.5, Save Draft, then Submit & Run. Confirm and open the run. Live starts, revisions and approval can incur provider charges. Use synthetic data and one fresh requirement per scenario.
4. **Initial approval.** In Run Monitoring wait for Design Approval. Check that Business Analyst and Solution Architect each ran once, revision is 0 of 2, and Developer has not started. Inspect the architecture output. Approve and confirm. Check that Developer follows the original approved design.
5. **Two revisions.** Start a fresh run. Note the run, approval and step IDs. Request Changes with blank feedback and verify validation. Enter “Add locking and a transaction boundary for concurrent renewal and hold requests.” Dismiss the confirmation once, then confirm. Expect Changes Requested on the old gate, one new Architect execution and a new pending review on the same run. Reopen the first approval and verify its original output and feedback. Select the highlighted gate again. Expect revision 1 of 2 and one remaining. Check the revised deliverable against the feedback.
6. Enter “Add an idempotency strategy and rollback tests.” Confirm Request Changes again. Verify revision 2 of 2, zero remaining and no Request Changes button. Approve the final revision. Check the Developer attempt input for the revised design. Confirm one Business Analyst, three logical Architect executions, three reviews and one Developer. Technical retries appear separately.
7. **Rejection and cancellation.** On another fresh run request a revision, wait for its review, enter a reason and reject. Expect Rejected with no Developer. For cancellation use a fresh run and Cancel run during revision or at its replacement gate. Check that completed decisions and artifacts remain, and no later gate starts.
8. **Access and replay.** Compare a read-only viewer with the assigned reviewer. Submit from one of two tabs and refresh the other. Expect a single revision for an identical request and a conflict for different feedback. Test actual concurrent requests in an isolated fixture. Apex mocks cover sequential replay and recovery, not simultaneous independent transactions.

## Step 4.6 handoff

Use the existing controller's revision counts, target agent, step IDs and action allowlist. Keep server validation authoritative. A future configuration surface must preserve the single approved edge, reject indirect targets and reserve step capacity. Revision comparison, arbitrary graph rewind and a global inbox are outside this step.
