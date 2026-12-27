# AgentOps architecture

## Requirement submission

The workspace saves business inputs on AI_Requirement__c and references a published AI_Workflow__c. The engine snapshots the selected AI_Agent__c configurations on AI_Run__c and records each attempt on AI_Step_Run__c. This step adds no objects or fields.

Open **AgentOps → Requirements**. The Requirements tab hosts `aiRequirementWorkspace`. A user with AgentOps_Access can search accessible records, save a named draft with a business description, and optionally add priority, acceptance criteria, context and a workflow. Select an active published version to inspect its limits, agents and routes. **Save Draft** makes no provider request. **Submit & Run** asks for confirmation before starting potentially billable execution.

The Lightning component calls `AIRequirementController` imperatively. The controller sanitizes errors and delegates to `AIRequirementService`. Both use sharing and user-mode data operations. Draft writes copy only editable fields. Queries return selected fields, and the preview projects parsed nodes into display text without exposing agent prompts, raw configuration or credentials. Execution history shortens errors and suppresses messages matching the existing secret detector. Lightning renders text without interpreting markup.

1. Saving a draft takes a row lock for edits and checks a revision derived from the modification time and stored business fields. A stale edit requires a refresh. The workspace confirms before discarding edits, requests browser unload protection and keeps unsaved input in memory during Lightning tab recreation.
2. Submission first saves pending edits. A separate launch transaction locks the saved requirement and checks the revision, required inputs and status. A retry requires the latest visible failed or cancelled run ID. The original submitted inputs remain read-only.
3. `AIRunService.initialize` locks and revalidates the workflow, validates active agents, stamps first submission metadata and persists the existing requirement, workflow and agent snapshots. It moves the requirement through Submitted to In Progress. `AIRequirementTrigger` guards lifecycle changes, submitted edits and deletes across API and standard record operations.
4. `AIWorkflowDispatcher.start` schedules the first Queueable. Launch requires a dispatch marker before returning the requirement and run IDs. An initialization or dispatch failure rolls back the launch, including submission metadata and the run. A previously saved draft survives.
5. Existing workers coordinate through run locks, ownership checks and a unique active requirement key. Only active runs can settle the requirement. Repeating a terminal cancellation cannot change a newer attempt. Provider calls happen in asynchronous agent workers.

See [orchestration](orchestration.md), [workflow definitions](workflow-definitions.md), [workflow configuration](workflow-workspace.md) and [implementation decisions](DECISIONS.md).
