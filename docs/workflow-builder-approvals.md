# Workflow Builder approval gates · Step 4.6

## Implementation

The existing Workflow Configuration workspace now includes Human Approval in the palette, node list and route preview. The node editor uses a filtered Lightning record picker for active Salesforce users. Salesforce resolves the saved User ID to a name under the viewer's access. Switching to Run Initiator clears the ID. Instructions are plain multiline reviewer text up to 8,192 characters. Approval labels are required and limited to 255 characters.

The editor writes the [existing approval and revision configuration](revisions.md) into schema version 1. The only graph edge is approved. Rejection ends execution. Request Changes re-enters one agent through the orchestration service. Disabling revisions clears the target and limit. Enabling starts with three revisions, with a range of 1–10.

The target must be reachable from start and lead through a single chain of successful agents to this gate. Each subsequent agent and the gate require one incoming edge. Each agent in the chain must route failure to a Failed end. Decisions and approvals cannot be crossed. The editor excludes cycles back to the agent. Label changes keep IDs stable, explicit ID changes update references and deletion requires unlinking first. Broken selections stay visible. The editor preserves other node properties.

AIWorkflowController continues to support incomplete drafts and checks the saved revision on publication. AIWorkflowValidator and AIApprovalNodeHandler enforce graph integrity, assignment, active user, revision constraints and step budget on the server. Published runs keep their definition snapshots. AIApprovalService, aiRunWorkspace and aiApprovalReview handle existing decisions and attempts. No new objects, permission grants, controllers or schema versions. AgentOps_Access and the existing AgentOps_Workflow_Manager publication grant remain separate.

### Changed files under force-app/main/default

- lwc/aiWorkflowWorkspace/aiWorkflowWorkspace.html, .js, .css, definition.js and **tests**/workspace.test.js
- lwc/aiWorkflowNodeEditor/aiWorkflowNodeEditor.html and .js
- classes/AIApprovalIntegrationTest.cls and AIRevisionTest.cls
- classes/AIApprovalNodeHandler.cls fixes first-file insertion for the Step 4.5 prerequisite

## Deployment and verification

Creative deployment 0Afaj00000wRfH0CAK included the missing Step 4.5 runtime and Step 4.6 builder. All 82 deployment tests passed. The approved scheduler pause was reversed after each attempt. The final reconciliation job 08eaj00001K1IgZAAV was verified WAITING with the same owner, hourly schedule and America/New_York time zone. No workflow data was changed.

All 67 Jest tests across seven suites passed. ESLint and the Git whitespace check passed. The three walkthrough agents were confirmed active in Creative. Automated execution used mock responses. The live Lightning walkthrough and provider calls were not performed.

Creative Apex run 707aj00001dT0hC passed all 111 project tests with 90% test-run coverage. Salesforce separately reported 26% org-wide coverage. AIWorkflowValidator reached 96%, AIApprovalNodeHandler 95%, AIRunService 90%, AIWorkflowController 88% and AIApprovalService 87%.

## Creative walkthrough

1. As an authorized workflow manager, open AgentOps → Workflow Configuration → New workflow. Set name to Design Review 4.6 and use a fresh key such as DESIGN_REVIEW46. Set Max Steps to 12 and Max Retries to 2. The longest path reserves ten steps including two revisions.
2. Under Nodes use New node type → Add node for every row below. Set Node ID and Label. Select the matching Active agent on each agent row. Set Terminal outcome on the ends. Add all nodes before setting links.

| ID            | Type           | Label                    | Success or approved | Failure |
| ------------- | -------------- | ------------------------ | ------------------- | ------- |
| start         | start          | Start                    | ba                  |         |
| ba            | agent          | Business Analyst         | architect           | failed  |
| architect     | agent          | Solution Architect       | design_review       | failed  |
| design_review | Human Approval | Solution Design Approval | develop             |         |
| develop       | agent          | Developer                | completed           | failed  |
| completed     | end            | Completed                |                     |         |
| failed        | end            | Failed                   |                     |         |

3. Wire the routes in the table. Use On approved for the gate. Select Run Initiator and enter “Review the technical design before development begins.” Enable Allow Revisions. Choose Solution Architect and set Maximum revisions to 2.
4. Inspect Preview. Save draft, reload Workflow Configuration and reopen the saved draft. Verify every gate setting and the approved route. Validate, resolve any errors and Publish. Confirm activation and check that the published version is read-only.
5. Live execution can incur provider charges. Under AgentOps → Requirements → New requirement enter a synthetic library renewal request. Require one renewal unless reserved, with a reason for denial and audit history. Choose Design Review 4.6 under Published workflow. Save Draft, then Submit & Run and confirm. Open the returned run in Run Monitoring.
6. At Waiting for Approval verify that only Business Analyst and Solution Architect have produced deliverables. Inspect the design, files, instructions, reviewer and revision 0 of 2. Choose Request Changes with “Specify how simultaneous renewal and reservation requests are handled.” Confirm. Check that only Solution Architect reruns and a new pending attempt appears at revision 1 of 2. Inspect both attempts and the earlier feedback. Approve the revised design and confirm. Wait for Developer and Completed. Check that Developer received the revised design.
7. For Specific User, select Create new version on the published workflow. Choose Specific User, search for a different active user with AgentOps access and shared run, step, approval and file access. Save and reopen to verify the name. Publish and submit a fresh requirement. The initiator sees read-only details. As the selected reviewer open Run Monitoring and decide. Cross-user continuation may wait for hourly reconciliation. To test isolation, leave a prior version waiting while publishing and verify its original reviewer, instructions, routing and revision limit remain.
8. In a separate draft version change Solution Architect failure to Completed. Reopen the gate. The original target should be marked invalid. Save draft, Validate and confirm publication is blocked. Restore Failed, check the target and validate again. Disable revisions and re-enable to check that the target clears and the default limit is 3. Set the target and limit back before publishing any intended changes.

## Follow-up

The client mirrors a subset of the server rules for immediate feedback. Keep these aligned if future releases expand revision eligibility. For Step 4.7 use the persisted pending approval, reviewer, run and attempt identifiers and the existing Run Monitoring review path. Preserve sharing and recheck current status before decisions. No notification or global inbox was added.
