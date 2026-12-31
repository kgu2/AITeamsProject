# AgentOps implementation decisions

## Step 5.5 follow-up — bounded batches

RUN-000017 stopped when a response requested six calls after four successful reads. Accept up to ten calls per model response within the original fifteen-call step budget. Return correlated refusals for excess calls within the bounded response and force final-only generation at exhaustion. Keep one tool invocation per Queueable. Compress workflow listings to paths and types to reduce replay overhead. Leave GitHub authorization, checkpoint ownership and standalone outputs unchanged.

## Sprint 5, Step 5.5

- Bind the project on the requirement and freeze repository identity at launch. Resolve immutable commit and tree IDs in the first tool-enabled Queueable, after launch DML. Keep them for subsequent reads and revisions.
- Keep Responses API storage disabled. The provider replays prior output items with correlated results. Agent prompts, repository content and tool grants are separate inputs. Never interpret repository instructions as authorization.
- Rotate job ownership on each checkpoint of the same step. Reuse the existing recovery sweep for chain exhaustion and interrupted reads. Fail closed on uncertain model outcomes. The file preview ceiling was 8,000 characters. The owner raised it to 20,000 on December 31, 2026, to match the change-set limit.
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

## Step 5.6 · Bind a reviewed File to one feature branch

Use an opt-in Developer system prompt marker and existing revision target to identify publishable output. The existing Text provider contract stays compatible. Strict Apex parsing and snapshot checks precede review. A Salesforce File holds the complete evidence even for small changes. Protect binding and checkpoints together on the approval so ordinary edits cannot redirect an approved job.

Require an explicit action by the approving project editor after successful workflow completion. Separate Git object construction from publishing so a lost response can be reconciled against a persisted commit. Never adopt an unconfirmed branch, including one that merely points at the expected base. Reduce limits to five text files and 50,000 proposed bytes to reserve space for original text and serialization. Accept manual retry and occasional orphaned objects instead of promising exactly-once external effects. Defer configurable write nodes to Step 5.8. See [limits and verification](github-publication.md).

## Step 5.6.1 · Separate the source of code from the revision target

Select an upstream GitHub Change Set node on the final approval. This allows QA and code review before the human decision. Step 5.6.2 extends revision routing to an upstream agent along a single success path. Select Developer to regenerate code and rerun subsequent reviewers. Selecting Code Reviewer repeats only the review. Retain marker-based direct approvals for existing Step 5.6 configurations. Changing an agent affects every new workflow run that uses it. Existing snapshots stay unchanged.

## Step 5.7 GitHub pull requests

Require a successful upstream publication on every path. Block target advancement and require fresh review. Default to draft. Retain the original approval identity and validate the publication File, repository, refs and comparison. After an uncertain write, prefer a missed creation to a duplicate. Keep PR lifecycle separate from run completion and use explicit refresh. Workflows without these actions retain manual publication. See [configuration, recovery and verification](github-pull-requests.md).

## Step 5.8 workflow safeguards

Keep the protected approval and Salesforce Files authoritative. Only the initiating reviewer may authorize workflow GitHub writes. Reuse the retry budget and original deadline when resuming a failed PR. Retain historical attempts and never replay an uncertain PR creation. Cancellation can record a returned receipt without reactivating the run. Preserve the seven objects and existing permission model. See [gap analysis, operating limits and verification](workflow-safeguards.md).

## Step 5.9 GitHub Actions

Default to monitoring and require explicit opt-in at project, action and approval for dispatch. Persist dispatch intent before the call and reconcile ambiguous outcomes without replay. Reject uncertain run identity and changed attempts. A failure analysis route must end Failed. Store bounded metadata and trusted links instead of raw redirected archives. See [configuration, evidence and limits](github-actions.md).

## Step 5.9.1 remediation

Keep stopping as the default. Reuse the configured revision path and current run, with a distinct post-publication cycle counter and a required PR. Select exact eligible CI step names, limit changes to originally approved implementation paths and stop on ambiguous evidence. Use the existing project policy and Run Initiator approval for each new commit. New paths, test modifications and material design changes require separate human scoping. See [decision details](remediation.md).

## Step 5.10 stabilization

Send business fields instead of the whole requirement record, because an old record status misled reviewers in RUN-000026. Let a human revision keep the content of its own corrective cycle while still blocking content from earlier cycles. Do not treat a recomputed GitHub merge commit as drift when head and base are unchanged. Keep repeated failures of the same step as a stop condition. See the [defect register](SPRINT_5_REVIEW.md#defect-register).

## Step 7.7 final approval and publication

Extend the Sprint 5 publication service instead of adding another one. Derive required evidence from the saved workflow, so a workflow without QA is not forced to have it and an agent cannot waive it. Bind the decision to one fingerprint in the existing approval field. Use the Git tree computed by the isolated runner as the expected result, because it proves the published repository equals the tested one. Compute blob IDs in Apex and compare them with GitHub. Record that the branch was absent before creating it, which makes a lost response recoverable without adopting an unknown branch. Block when the target moves and require a new run. Refuse unpublished approvals from earlier releases when their workflow has required checks. See [configuration, recovery and verification](sprint-7.md#step-77--final-approval-and-publication).
