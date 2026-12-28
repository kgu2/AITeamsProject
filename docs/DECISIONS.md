# AgentOps implementation decisions

## Step 5.5 follow-up — bounded batches

RUN-000017 stopped when a response requested six calls after four successful reads. Accept up to ten calls per model response within the original fifteen-call step budget. Return correlated refusals for excess calls within the bounded response and force final-only generation at exhaustion. Keep one tool invocation per Queueable. Compress workflow listings to paths and types to reduce replay overhead. Leave GitHub authorization, checkpoint ownership and standalone outputs unchanged.

## Sprint 5, Step 5.5

- Bind the project on the requirement and freeze repository identity at launch. Resolve immutable commit and tree IDs in the first tool-enabled Queueable, after launch DML. Keep them for subsequent reads and revisions.
- Keep Responses API storage disabled. The provider replays prior output items with correlated results. Agent prompts, repository content and tool grants are separate inputs. Never interpret repository instructions as authorization.
- Rotate job ownership on each checkpoint of the same step. Reuse the existing recovery sweep for chain exhaustion and interrupted reads. Fail closed on uncertain model outcomes. Preserve the existing 8,000-character file preview ceiling.
- Keep standalone Test Agent prompt-only because it has no bound requirement or run. See [limits, security and verification](repository-tool-calling.md).

## Sprint 5, Step 5.4

- Reuse the existing tool configuration long text field for distinct metadata names. Blank and empty array both mean no grants. Validate syntax in historical snapshots without enabling execution in workflow or standalone model paths.
- Use a closed schema and an explicit Apex handler mapping. Disable writes and approval-gated operations even when assigned. Limit branch inspection and content to the exact effective project target, while allowing bounded branch name discovery.
- Only trusted Apex may supply standalone agent and project context. Reject all workflow identifiers until Salesforce records can establish the entire project and agent binding. No new business object, junction, credential, permission set or public execution endpoint.

## Sprint 5, Step 5.3

The owner approved Option A to create the missing seventh object AI_Project__c as planned. Leave Creative's Project__c and its data untouched. Store an explicit target only when supplied. A blank target follows the verified default on each test. Require a saved configuration for GitHub checks and reject stale responses after callouts.

## Sprint 3, Step 3.8

- Reserve the first three-digit attempt number for initial execution. Validate at most 998 retries in the editor and on the server. Existing records were not rewritten. Clone and correct any legacy version configured for 999 retries before a new launch.
- Share agent configuration checks between publication, snapshot creation and request building. Keep workflow-only bounds in workflow validation. Preserve standalone execution.
- Keep sensitive-header suppression while allowing a Markdown heading ending in `authorization:** ` followed by prose. Test both the observed heading and sensitive header examples. This remains a heuristic.
- Preserve the existing manager-only grant pending an access-model decision. Moving publication permission into AgentOps_Access would grant lifecycle operations to ordinary users. Removing the manager set requires explicit approval and a replacement assignment strategy.
- Accept backend execution and Lightning behavior separately. Keep Sprint 3 open until browser acceptance and the permission-set discrepancy are resolved.

## Sprint 3, Step 3.7

- Workflow runs have a requirement, workflow and lifecycle status. For In Progress runs, a next execution timestamp means waiting, including scheduled retries. An absent active key or dispatch/recovery marker means queued. A claimed execution means running. These phases describe persisted orchestration state, not live provider activity.
- Success rate is Completed divided by Completed + Failed + Cancelled. With no terminal runs the rate is undefined. Average duration uses the latest 500 Completed runs with start and completion timestamps. It excludes active, failed and cancelled runs. These bounds avoid reading all historical rows for date arithmetic.
- Recorded usage sums run totals exactly once. Step totals are displayed separately. A failed agent attempt with zero counters is treated as unknown because the engine initializes counters before a provider response. Remaining budget subtracts recorded usage only. No price or billing estimate is inferred.
- Monitoring uses existing records and polling. It adds no objects, fields, permission sets, streaming services or job schedules. Use Requirements for eligible reruns. Monitoring has no step restart action.

## Sprint 3, Step 3.6

- The Requirements tab replaces the standard requirement navigation item in AgentOps. Step 3.6 reuses AgentOps_Access and the five objects implemented so far. The master plan reserves AI_Approval__c for Sprint 4 and AI_Project__c for Sprint 5. No standalone preview component existed. The workspace renders the service's restricted preview directly.
- Draft persistence and launch have separate commit boundaries so a failed launch preserves the user's edits. Submission and first enqueue share one transaction. The client disables actions during requests. Server checks combine revision comparison under lock, lifecycle eligibility and the existing unique active key. This prevents overlapping runs for a requirement. Independent new drafts with identical text are allowed.
- Retry preserves original submission attribution and the workflow reference. An unavailable version cannot start a new attempt. Create a new draft to change the requirement or choose another version. Check provider usage before retrying an uncertain outcome.
- Search returns the newest 50 matching records. The selector loads up to 500 active published workflows. History shows the latest 25 visible runs. Refresh to update status and elapsed duration. Unsaved edits retained in page memory do not survive closing the browser.
- Step 3.6 originally linked to standard AI Run records. Step 3.7 redirects those links to the monitoring tab.
