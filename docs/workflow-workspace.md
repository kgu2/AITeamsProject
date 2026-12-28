# Workflow Configuration

Open **AgentOps → Workflow Configuration**. The original AI Workflows object is still available from the App Launcher. The new workspace replaces its navigation item in AgentOps.

## Access and versions

AgentOps_Access provides access to the tab and controller. Record sharing, object permissions and field permissions limit what a user can view and save. Assign AgentOps_Workflow_Manager only to authorized managers who publish, clone or archive. Publishing activates the new version and deactivates the previous version for new runs. Archiving removes availability for new runs. Existing run snapshots remain unchanged.

A new draft starts at version 1. Use a unique family key containing letters, digits and underscores. The workspace fixes it on the first save. If another person saves a change after you load the draft, the workspace rejects your stale save or publish. Copy your JSON and any unsaved settings before refreshing and reconciling your changes.

## Verify the BA-to-Architect flow

The development org contains WORKSPACE_VERIFICATION_V1 (published) and WORKSPACE_VERIFICATION_V2 (draft). Use those versions for inspection. Choose a fresh key when repeating these steps.

1. Select **New workflow**, enter the name and key and review the default limits.
2. Open **Nodes**. Add a start, two agents and two ends. Label the agents Business Analyst and Solution Architect and select their active agent records. Set the two end outcomes to Completed and Failed.
3. Set start success to Business Analyst, BA success to Solution Architect and Architect success to Completed. Route both failure transitions to Failed.
4. Inspect **JSON** and **Preview**. Edit JSON and select **Apply JSON** or switch views. Invalid JSON stays in the editor until corrected or reverted. The parser may reject unsupported properties during save or validation. Unknown properties are retained in the editor.
5. Select **Validate**. Follow a node ID in the results to resolve a problem. Save the draft and choose **Publish**. Confirm activation. Publication validates the current saved revision again.
6. Verify the published settings and JSON are read-only. Select **Create new version**, check that the draft is editable and reopen V1 to compare. Test **Archive** only on a version you intend to retire.

## Editing rules

See [Human Approval configuration and verification](workflow-builder-approvals.md) for reviewer assignment, approved routing and revision targets. Changing a node ID updates revision references. Unlink a revision target before removing it.

Renaming an ID repairs startNode, transition targets and decision outcome paths. A referenced node cannot be removed until its incoming links and dependent paths are changed. Changing type asks for confirmation because it resets the type-specific configuration and outgoing transitions.

Decisions accept the [existing deterministic operators and context paths](orchestration.md). Start-node token limits can be set in the form. The two-hour execution deadline is fixed by the run service. **Preview** lists nodes in definition order and shows their named routes. It does not execute a workflow, submit requirements or call a model.

The workflow and agent catalog is loaded in one request, with detailed definitions fetched on selection. Search and status filtering run locally. For very large catalogs, server pagination would be appropriate.
