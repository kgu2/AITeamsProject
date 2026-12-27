# AgentOps Sprint 3 technical review

December 27, 2026 · Step 3.8 · Creative Developer Edition

## Executive summary

**Sprint 3 remains open.** One synthetic Account Management Workspace submission completed both agent calls, all four steps and the requirement. The monitoring service now returns both saved deliverables. The remaining acceptance work concerns Lightning behavior and a permission-set discrepancy. No Sprint 4 code was added.

The checkout had no AGENTS.md or docs/IMPLEMENTATION_PLAN.md. The root master plan supplied scope. The new plan index points to it. Review covered the DX package, scripts, configuration, tests and metadata through inventory, automated checks and targeted source inspection. This was not an exhaustive line-by-line security audit. Browser automation was unavailable.

## Actual architecture and implemented functionality

- AIWorkflowParser checks JSON shape, allowed properties, schema version, IDs and node types. AIWorkflowValidator enforces one start, exact transition names, valid targets, terminal outcomes, reachability in both directions, acyclicity, longest path and agent availability. Reserved future types fail publication. AIDecisionNodeHandler permits typed comparisons on specified requirement, usage, sequence and outcome paths. It does not evaluate arbitrary expressions or use generated text as a transition target.
- AIWorkflowService validates under family locks, deactivates prior active versions and publishes transactionally. AIWorkflowTrigger blocks direct lifecycle changes and edits/deletes of published history. The editor checks a locked revision. Cloning creates a separate draft. Unique keys prevent duplicate versions and active families. Private sharing can hide family members, so competing clones or publications may fail and require refresh. Simultaneous lock contention was not measured.
- AIRequirementService separates editable draft persistence from transactional launch. AIRunService locks and validates the requirement and active published workflow, freezes inputs and agent defaults, and synchronizes lifecycle state. The first dispatch shares the launch transaction. Triggers protect submitted inputs and managed history. Replaying a saved submission is distinct from independently creating two drafts with identical text.
- AIWorkflowDispatcher and AIWorkflowDispatchQueueable persist a queued attempt with key, job ID and token. AIWorkflowExecutionQueueable attaches AIExecutionFinalizer. AIRunService.executeClaim checks ownership before evaluation and again under lock after the callout. AIOrchestrationEngine uses AINodeHandlerRegistry and AITransitionService for one node. AIExecutionContext restores snapshots and prior outputs. AgentExecutionService is the executor. LLMService selects OpenAIProvider. There is one synchronous HTTP call per agent attempt, with no tool loop or DML before the call.
- AIRetryService classifies 429, selected 5xx and recognized connection failures. Separate attempts retain sequence, deadline and budget. Backoff doubles from one minute to an hour and honors longer Retry-After values. Exhaustion follows the failure edge. Incomplete responses including output exhaustion, invalid output and uncertain transport do not enter automatic correction loops. Missing usage limits further execution. Recorded usage can undercount failed or cancelled requests.
- AICancellationService revokes ownership and best-effort aborts queued work. Late results cannot commit. AIRecoveryScheduler runs AIRecoveryService.sweep. Finalizer and sweep use the same locked reconciliation path. A lost dispatch gets one replacement. An abandoned agent claim fails with an unknown external outcome. A retryable server error or manual rerun can repeat external work. There is no exactly-once provider guarantee and cancellation cannot interrupt HTTP already sent.

### Data model

All five current objects have private internal and external sharing. AI_Agent__c has a required unique external agent key. AI_Workflow__c has a required unique external developer key, nonunique external family key, numeric version and unique active-family marker. Status moves from Draft to Published to Archived. AI_Requirement__c looks up workflow and submitting User. Draft submission moves through Submitted to In Progress. AI_Run__c looks up requirement and workflow, stores workflow/agent snapshots and JSON context, and uniquely marks the active requirement. Runs and requirements settle as Completed, Failed or Cancelled. AI_Step_Run__c looks up run and agent, uses a unique external execution key, and records Queued, Completed, Failed or Cancelled per attempt. Some lookups are optional in metadata. Services enforce workflow linkage for managed runs.

No unused field name surfaced in the source reference scan. Tool and output schema fields serve as unsupported-configuration checks. Context and run counters overlap intentionally for consistency checks. Step and run activity timestamps have different scopes. No fields were removed. AI_Approval__c and AI_Project__c remain future objects.

## Findings and resolution

| Severity | Finding                                                                                                          | Disposition                                                                                                                                |
| -------- | ---------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| High     | Active agents with unsupported tools or schemas could publish, then fail initialization.                         | Shared configuration validation now runs before publication and at execution. Explicit workflow output caps below 16 also fail validation. |
| Medium   | Monitoring suppressed a complete BA output and its handoff because of the Markdown heading “CRUD authorization”. | Adjusted header detection, added sensitive-header regressions and verified the original record through inspect.                            |
| Medium   | The editor and validator allowed 999 retries while the three-digit attempt field fits 999 total attempts.        | Both now cap retries at 998. Existing versions with 999 must be cloned and corrected before launch.                                        |
| Medium   | Both source and Creative already contain AgentOps_Workflow_Manager in addition to AgentOps_Access.               | Open. Preserved separation of duties. Removing metadata or expanding ordinary users' publication rights needs approval.                    |
| Low      | Root checklist and requested document paths diverged from the checkout.                                          | Added the plan index and updated status and decisions. No persistent agent instructions changed.                                           |
| Low      | Jest wrapper expects API 60 while DX targets 67. Repository formatting check reports existing differences.       | Direct Jest and scoped formatting checks used. Align tooling separately.                                                                   |

No confirmed Critical or unresolved High defect emerged in the exercised paths.

## Scenario results

PASS describes the evidence in the row. Staged tests use synthetic fixtures, HttpCalloutMock, simulated dispatch, a controlled clock and separate future transactions. They do not reproduce parallel Salesforce transactions.

| ID     | Result  | Evidence                                                                                                                                                  |
| ------ | ------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- |
| E2E-01 | PASS    | RUN-000011 and AIAsyncWorkflowTest.handoff completed BA → Architect.                                                                                      |
| E2E-02 | PASS    | Historical inspect contained the complete JSON-serialized BA text in Architect input.                                                                     |
| E2E-03 | PASS    | AIOrchestrationTest.decisions exercised match, otherwise and invalid values.                                                                              |
| E2E-04 | PASS    | New retrySuccess staged 429 then HTTP 200, two attempts and one successful usage increment.                                                               |
| E2E-05 | PASS    | permanent verified 401 without retry. AIOrchestrationTest.failures reached Failed.                                                                        |
| E2E-06 | PASS    | retryExhaustion verified two failures and the configured failure target.                                                                                  |
| E2E-07 | PASS    | AIRequirementTest.lifecycle rejected stale and repeated submissions.                                                                                      |
| E2E-08 | PASS    | New independentVersions held two active runs, cancelled one and preserved the other's claim and input. Interleaved test only.                             |
| E2E-09 | PASS    | realDispatchAndCancel, cancelDuringCall and retryCancellation covered queued, in-flight and delayed work.                                                 |
| E2E-10 | PASS    | lostDispatch, stale and finalizerGuard checked bounded replacement, uncertain outcome and stale ownership.                                                |
| E2E-11 | PASS    | independentVersions published v2 and archived v1 while the first run retained its v1 retry settings.                                                      |
| E2E-12 | PASS    | AIOrchestrationTest.lifecycle exercised changed and deactivated source agent with frozen instructions.                                                    |
| E2E-13 | PASS    | limits, deadline and retry checked token/step denial, expiry and unchanged retry ceilings.                                                                |
| E2E-14 | PASS    | Denied-user, sharing, direct DML and lifecycle tests across workflow, agent, requirement and monitoring suites.                                           |
| E2E-15 | PASS    | New largeOutput verified a 33,000-character mock output round trip through ContentVersion and monitor file metadata.                                      |
| E2E-16 | PASS    | AgentExecutionServiceTest and AgentTestingControllerTest covered standalone execution, defaults and failures.                                             |
| E2E-17 | PASS    | schedule and recoverFlagged plus Creative CronTrigger reconciliation. Actual next hourly firing was not observed.                                         |
| E2E-18 | BLOCKED | Jest passed deep links, retry grouping, polling, visibility, backoff, overlap and terminal cleanup. Live Lightning navigation and polling need a browser. |

## Deployment, scheduler and tests

Verified the agentops-dev alias against Creative Developer Edition. Initial deployment 0Afaj00000wNqPVCA0 failed before tests on scheduled Apex dependencies. No active runs or executing workflow jobs were found. The queued ScheduledApex entry belonged to AIRecoveryScheduler. Original job 08eaj00001JsAyOAAV ran as 0054x000001xY61AAE in America/New_York with cron `0 0 * * * ?`. A CLI stdin preamble interrupted the first pause script. The job was restored and verified as 08eaj00001JtOo2AAF before retrying. The guarded retry restored the schedule in finally.

- 0Afaj00000wNqZBCA0 succeeded with six components and 71/71 tests. Deployed class coverage was 64/66 lines for AgentExecutionService, 298/332 for AIRunService and 138/143 for AIWorkflowValidator.
- 0Afaj00000wNpLOCA0 succeeded with the two monitoring classes and 71/71 tests. AIRunMonitoringService covered 251/277 lines. Both deployments used RunSpecifiedTests with all 12 repository classes and met deployment coverage requirements. No production deployment, unrelated job changes or org-wide setting changes.
- Final query returned exactly one WAITING reconciliation job, 08eaj00001JtU0YAAV, same owner, cron and zone. Next fire at verification was December 27, 2026, 03:00 EST (08:00 UTC).
- Separate Apex run 707aj00001dIlGZ before the monitoring patch reported 77 passed, zero failures or skips including six setup results, **91% test-run coverage**. This is not org-wide coverage. Dispatcher 84%, engine 97%, transition 90%, context 95%, agent handler 86%, workflow service 88%, parser 92%, requirement service 94%, retry 100%, recovery 90%, cancellation 92%, both Queueables, scheduler and finalizer 100%, OpenAIProvider 99%.
- Final distinct test count **120 passed, 0 failed, 0 skipped** across 71 Apex methods and 49 Jest tests in six suites. Repeated runs and setup were excluded. ESLint passed. All 172 package XML files parsed. Repository Prettier check flagged 178 untouched files on the final run. All changed files passed scoped Prettier and git diff --check passed. No configured Apex static analyzer was found.

## Live execution and deliverable quality

Created a separate Software Development QA 38 family, QA_ACCOUNT_38_V1, using the sample graph, four-step limit, zero retries and 32,000 tokens. Validated and published it with the two active core agents. Saved and launched Account Management Workspace QA 38 through AIRequirementService. Exactly one run, RUN-000011, started at 07:40:50 UTC and completed at 07:42:02 UTC. Observed BA and Architect in progress. Both run and requirement reached Completed. Each step had one attempt.

| Step               | Input | Output | Total |
| ------------------ | ----: | -----: | ----: |
| Start              |     0 |      0 |     0 |
| Business Analyst   |   732 |    966 | 1,698 |
| Solution Architect | 2,041 |  1,438 | 3,479 |
| Completed          |     0 |      0 |     0 |
| Total              | 2,773 |  2,404 | 5,177 |

Both artifacts were inline. Reopening monitoring detail returned four attempts. After the redaction fix both inspect outputs equaled saved context and the Architect input contained the serialized BA output. No second live provider run was needed. The published QA version and synthetic history remain in Creative.

The BA delivered a summary, eight functional requirements, security/reliability/testability constraints, eight acceptance criteria, assumptions, scope boundaries and open questions. It explicitly separated CRUD authorization from the unresolved create/delete scope. The Architect traced all eight criteria to LWC components, controller/repository boundaries, user-mode data access, sharing and FLS, Name/Id keyset pagination, stale-write protection, automated tests and delivery tasks. The design incorporates the BA analysis. It still leaves field allowlists, matching rules, page size and conflict UX unresolved. Ask future prompts for measurable performance targets, explicit cursor validation, permission fixtures and a tested stale-write contract. Generated design correctness was not demonstrated by executing generated code.

## Security, limits and technical debt

- Reviewed sharing declarations, user-mode queries and DML, record edit checks, custom permission checks and parent-scoped attempt inspection. AgentOps_Access grants controller and external principal access with no object delete or View All grant. Salesforce Files use run-linked FirstPublishLocationId and user-mode version reads. File availability depends on sharing and retention. Text rendering and fixed decision operators limit injection. No tool or arbitrary query executor is exposed. Model output cannot authorize a new operation. Untrusted text can still distort subsequent analysis.
- Named Credential OpenAI supplies the provider endpoint and principal. Targeted credential-pattern and debug-site review found no literal provider credential. Redaction is heuristic. Keep secrets out of records, Files, prompts and test fixtures. Users with direct field access can see more than the monitoring projection.
- Each node normally consumes two jobs. The root requests depth 16, workers enqueue at most one child, and the hourly sweep takes ten candidates. Long waits, queue saturation or invisible private records can delay recovery past the two-hour deadline. The five-minute stale threshold checks job liveness first. Monitor async capacity, scheduler visibility and backlog. No load, heap or CPU benchmark was run.
- Graph validation batches agent lookup. Snapshotting reads agent data again. File-backed prior outputs require additional SOQL. Numerous large agents or escaped JSON can exhaust heap or CPU before nominal limits. Prior text is bounded at 200,000 characters, prompts at 400,000 and artifacts at 500,000. Output above 32,000 characters and serialized state above 120,000 use Files. Token reservations estimate input from bytes plus overhead. The ledger is not a billing guarantee.
- Dispatcher, run service and reconciliation have mutual references. Keep processOne limited to unscheduled isolated work. Avoid adding a competing asynchronous chain. Static services use mock HTTP and test seams, with limited constructor injection.
- Playground, agent builder/tester, workflow editor/node editor, Requirements and Run Monitoring use Lightning controls and plain text. Requirements and workflow editing guard dirty changes. Monitoring guards in-flight requests and clears timers on exit. Browser-specific focus, accessibility, clipboard, tab recreation and file preview remain unverified.

## Manual verification

1. In Creative, open AgentOps → Workflow Configuration. Inspect Software Development QA 38 v1, its five nodes, failure edges, read-only behavior and limits. Confirm an ordinary user cannot publish.
2. Open Requirements → Account Management Workspace QA 38. Verify read-only inputs, Completed status and one history row. Follow RUN-000011 to Run Monitoring, inspect both outputs and compare totals above. Confirm no terminal detail polling over at least 15 seconds.
3. At the next authorized synthetic UI run, use a fresh QA family and the same graph, budget and zero retries. Validate and publish, save a separate synthetic draft, confirm Submit & Run once and open the new run immediately. Watch the timeline grow without manual refresh. Check the network panel for non-overlapping requests, hidden-tab pause, resume and terminal stop. Verify both terminal statuses and reopen history. Avoid resubmitting the completed fixture.
4. Exercise keyboard focus, screen-reader labels, dirty navigation, error recovery, clipboard and accessible file preview/download with an authorized large fixture. Check denial with an unrelated user. True simultaneous submissions and competing family updates remain separate concurrency tests.

## Sprint 4 readiness

**Hold acceptance.** The registry and persisted context provide extension points. Current validation rejects approvals, transition resolution rejects waiting, and context forbids revisiting a node. Before implementation define durable waiting and resume ownership, the planned approval record, authorized approvers, immutable decision history, idempotent approve/reject/request-revision operations, cancellation and deadline semantics while waiting, and bounded revision identities that preserve budgets and old outputs. Resume through the existing dispatcher. No approval implementation was started.
