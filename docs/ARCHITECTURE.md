# AgentOps architecture

This page explains how AgentOps works today. The [history by step](#history-by-step) below records how each part was added.

## The whole picture

```mermaid
flowchart LR
  U[Person] -->|request, approvals| B[Build tab]
  subgraph SF[Salesforce org]
    B --> E[Workflow engine]
    E --> A[Agents]
    E --> G[Approval gates]
    E --> P[Publication]
  end
  A -->|prompt| O[OpenAI]
  A -->|read only| R[(agentops-sandbox on GitHub)]
  P -->|branch and pull request| R
  R -->|test results| E
  U -->|merges| R
  R -->|GitHub Actions deploys| SF
```

There are two repositories. **AITeamsProject** holds AgentOps itself. **agentops-sandbox** holds the code that the agents build, and the GitHub workflows that test and deploy it. AgentOps never writes to its own repository.

## What happens in a run

1. The person describes a change in the **Build** tab. AgentOps saves it as a requirement and starts a run.
2. The run keeps its own copy of the workflow, the agent settings and the commit of the sandbox. Later edits do not affect it.
3. Each step runs as its own background job. It claims the step, does the work, saves the result and starts the next step.
4. An agent step sends the requirement and earlier results to the model. The model may ask to read files. AgentOps checks every such request against the agent's own list of allowed tools.
5. The Developer returns a list of changed files. AgentOps checks paths, sizes, secrets and original file versions before it accepts the list.
6. At an approval the run stops and waits. It uses no job while it waits.
7. The final approval is tied to the exact files by a fingerprint. If anything changes afterwards, publishing is refused.
8. AgentOps creates a new branch and a draft pull request, then waits for the tests on GitHub.
9. If a test fails, an agent analyzes it, the Developer proposes a correction, and the person approves again. This can happen twice.
10. The person merges. GitHub deploys the change, and the Build tab shows the result.

## Main parts

| Part             | Classes                                                         | Job                                                                                   |
| ---------------- | --------------------------------------------------------------- | ------------------------------------------------------------------------------------- |
| Screens          | `aiBuild`, `aiRunWorkspace`, `aiMyApprovals` and others         | The Build tab, and detailed screens for administrators                                |
| Engine           | `AIRunService`, `AIWorkflowDispatcher`, `AIOrchestrationEngine` | Runs steps in order, one claim at a time                                              |
| Recovery         | `AIExecutionFinalizer`, `AIRecoveryService`, `AIRetryService`   | Restarts lost work every hour, retries short outages                                  |
| Agents           | `AIAgentNodeHandler`, `AIToolLoop`, `LLMService`                | Prompt, tool requests, answer                                                         |
| Tools            | `AIToolRegistry`, `AIToolExecutor`, `AIGitHubToolHandler`       | Nine read-only tools, and one test request for the Developer. Each request is checked |
| Code changes     | `AIChangeSet`, `AIRepositoryPolicy`                             | Accept or refuse proposed files                                                       |
| Approvals        | `AIApprovalService`, `AIPublicationGate`                        | Who may decide, and on exactly what                                                   |
| Publication      | `AIGitPublication`, `AIGitPull`                                 | The only code that writes to GitHub                                                   |
| Tests and repair | `AICiGate`, `AIRemediation`                                     | Wait for GitHub, start a correction                                                   |
| Limits           | `AIContextBudget`, `AIUsageBudget`                              | Tokens per request, per run and per month                                             |
| Storage          | `AIFileCleanup`                                                 | Removes old working Files, keeps approval evidence                                    |

## Data

| Object              | One record is                                              |
| ------------------- | ---------------------------------------------------------- |
| `AI_Project__c`     | A GitHub repository, its tests and its monthly budget      |
| `AI_Agent__c`       | An agent: instructions, model and allowed tools            |
| `AI_Workflow__c`    | A version of a workflow. A published version never changes |
| `AI_Requirement__c` | A request from a person                                    |
| `AI_Run__c`         | One attempt to fulfil a request                            |
| `AI_Step_Run__c`    | One step of a run, with its input, result and tokens       |
| `AI_Approval__c`    | One decision, and what was shown to the person             |

Long texts and code proposals are Salesforce Files attached to the run. Tools are custom metadata (`AI_Tool__mdt`).

## Rules that protect the process

- Text from requirements, repository files, tests and models is data. It cannot choose a step, grant a tool or approve.
- Only `AIGitPublication` and `AIGitPull` write to GitHub, and only after an approval. They never write to `main`, force a branch or merge.
- Agents cannot change GitHub workflows, access settings, secrets, project instructions or test configuration.
- Keys are stored in Salesforce Named Credentials. They are never in code, logs or prompts.
- Every run has limits for steps, time, tokens and corrections.

See [security tests and risks](security-tests.md) for how these rules are tested and what remains.

## From merge to Salesforce

A merge into `main` of the sandbox starts `salesforce-deploy.yml`. It runs lint and component tests, signs in to the one allowed org, checks that nobody changed the same files in Salesforce, makes a dry run and then deploys. Access settings and deletions are never deployed. See the [auto-deploy plan](auto-deploy-plan.md).

## Technical decisions

[DECISIONS.md](DECISIONS.md) lists the decisions and their reasons. The most important ones:

- **Background jobs, not one long transaction.** Salesforce limits the time of a transaction, and a model can take a minute.
- **The workflow is data.** An administrator can change steps without new Apex.
- **Files for large results.** A text field holds 131,072 characters.
- **GitHub runs the tests.** Salesforce cannot run Node or Jest.

# History by step

The sections below were written when each step was built. Where they differ from the overview above, the overview is current.

## Repository roles

| Repository         | Role                                                                                                                                                             |
| ------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `AITeamsProject`   | Maintains the AgentOps orchestration platform, Salesforce metadata and Apex services.                                                                            |
| `agentops-sandbox` | Owns `.github/workflows/agentops-inspect.yml` and `agentops-ci.yml`. Use this independent Git repository for inspection, future code changes and test execution. |

Resolve the execution target from the authorized Salesforce project configuration. For this project, verify that it points to `agentops-sandbox`. Never infer the target from the orchestration checkout's Git remote.

The [Sprint 5 review](SPRINT_5_REVIEW.md#final-architecture) summarizes the current seven objects, workflow nodes, tools and safeguards. The sections below record each step.

## Step 6.5 context versioning and traceability

The [repository baseline and execution manifest](context-traceability.md) extend the existing run snapshot and step trace. The original target commit, tree and instruction identity survive approval and recovery. A corrective cycle separately identifies its verified PR head. Execution details distinguish direct reads, cache hits and proposed artifact versions. Publication checks the signed version and digest against the producing step and validates the current target against the approved baseline.

## Step 6.4 context and token management

[AIContextBudget](context-budget.md) measures assembled workflow requests and reserves output before model dispatch. The tool loop uses its existing step history to reuse file reads and deterministically reduce completed exploration results. Mandatory instructions, requirements, previous deliverables, approval bindings, response schemas and provider continuations remain intact. Run Monitoring exposes estimates alongside reported usage. No additional repository store or configuration is required.

## Step 6.3 autonomous workflow agents

[The existing tool loop](repository-tool-calling.md) binds a verified project and pins its commit and tree once per run. Workflow agents with a file-read grant receive root AGENTS.md as untrusted reference data. They can request tools through the provider adapter, inspect results and finish without any manual file selection. Only final responses enter the artifact and transition path. The existing change-set validation, review and approved artifact hash govern publication.

## Step 6.2 repository exploration

The existing [tool framework](agent-tools.md) exposes [list_files, read_file and search_code](repository-exploration.md) through the GitHub handler. Agents choose paths and queries within their authorized workflow snapshot. Only the configured project and trusted Apex supply repository identity and revision. No new storage, indexing service, credentials, provider adapter or loop is required.

## Step 6.1 repository-based context

GitHub owns project technical knowledge and provider-independent development instructions. [AIProjectContextService](project-context.md) reads optional root AGENTS.md at a resolved commit. Salesforce retains agent configuration, orchestration, approvals, tracking and artifacts through the same seven objects and AgentOps_Access. Repository text has no authority over permissions, security controls or approvals.

## Step 5.10 stabilization

Agent prompts receive only the requirement's name, description, acceptance criteria, additional context and priority. The CI gate still pins the PR head and base. It requires a current merge commit only when GitHub reports a result for the merge commit itself.

## Sprint 5.5 repository context

[Native function calling and recovery](repository-tool-calling.md) link an optional requirement project to a run snapshot. Tool-enabled agents use the existing claimed Queueable to pin the commit and alternate provider rounds with individually authorized reads. Each checkpoint rotates the job token and leaves the node incomplete. A terminal response follows existing artifact, approval, revision and transition rules. Model continuation items and repository results stay in protected run state or Salesforce Files. Step traces contain only bounded summaries. Repository excerpts are transmitted to the configured model provider.

## Sprint 5.4 controlled agent tools

The [tool registry and execution contract](agent-tools.md) use AI_Tool__mdt records and the existing AI_Agent__c.Tool_Configuration__c field. Agent Builder renders the catalog and saves through Lightning Data Service. AIAgentTools validates changed grants. AIToolExecutor authorizes each request before passing it to an allowlisted handler. AIGitHubToolHandler resolves verified projects through AIProjectGitHubService and delegates reads to AIGitHubService.

## Sprint 5.3 project repository configuration

The seventh planned private object, AI_Project__c, stores [optional repository settings](project-github.md). AIProjectGitHubController exposes only project-scoped operations. AIProjectGitHubService uses AIGitHubService, checks saved revisions under lock after callouts and resolves the effective branch. The AIProject trigger invalidates stale verification on all configuration writes. No workflow or agent execution path depends on a project.

## Sprint 5.2 GitHub REST service

The [read-only GitHub service](github-service.md) sits between AIGitHubConnection and AIGitHubClient. The client owns Named Credential transport and safe HTTP errors. The service validates paths and references, bounds pagination and file decoding, and returns typed results. Existing verification methods remain available. No workflow node or tool registration invokes these reads. Repository data is untrusted and must stay out of logs and executable instructions.

## Sprint 5.1 GitHub connection

`AIGitHubConnection` is a standalone, with-sharing Apex service. It performs only GET /user and GET /repos/{owner}/{repo} through `callout:AgentOps_GitHub`. It validates path segments and returns only statusCode, outcome and the verified identity. It does no DML, workflow dispatch, logging or retries.

The secured endpoint delegates Authorization to the Custom external credential `AgentOps_GitHub_External`. Salesforce merges its Token parameter into a bearer header for the shared named principal `GitHub_Principal`. AgentOps_Access grants principal use. Review assignees before [populating the credential and verifying access](github-connectivity.md).

## Sprint 4 approval execution

The [Sprint 4 review](SPRINT_4_REVIEW.md) documents the six deployed objects, two permission sets and remaining acceptance checks. An approval node in the run's JSON snapshot pauses dispatch at a private Pending record. The initiator or a specified active user decides under lock. Approval follows the approved edge, rejection terminates the run and cancellation closes a waiting request. The [builder](workflow-builder-approvals.md) limits [revisions](revisions.md) to the immediate successful agent. Each replacement retains earlier steps and File versions and opens a new review. Only current outputs feed downstream work.

[My Approvals](my-approvals.md) and native notifications link to the exact attempt in Run Monitoring. Assignment grants approval read access. Run, step and File sharing remain separate. The existing hourly scheduler picks up due cross-user work and excludes waiting gates.

## Execution boundaries verified in Step 3.8

The [Sprint 3 review](SPRINT_3_REVIEW.md) records Creative evidence and remaining acceptance work. The root master plan describes future capabilities. Start, agent, decision, [approval](approvals.md) and end nodes can publish. The graph must be acyclic. AIWorkflowService locks visible family members and the workflow trigger consumes a one-use lifecycle authorization. Unique developer and active-family keys constrain concurrent writes across private records.

AIWorkflowValidator and AIRunService use AgentExecutionService configuration checks. Agents use text with no tools or output schema. A configured workflow agent output limit must be at least 16. Max Retries is 0–998 because the original attempt occupies slot one. Workflow defaults are resolved when snapshotting. The execution context stores references to oversized artifacts using immutable version IDs.

The dispatcher claims a step in one transaction. A separate execution Queueable reads the claim, calls the provider if needed, locks the run again and verifies ownership before writing. AIExecutionFinalizer and AIRecoveryScheduler converge on the same reconciliation logic. Cancellation revokes local execution authority. Provider work already sent may still be billed.

The repository and Creative contain AgentOps_Access and a separate AgentOps_Workflow_Manager grant for Manage_AI_Workflows. This differs from the requested single-set baseline. Consolidation requires an authorization decision.

## Run monitoring

Open **AgentOps → Run Monitoring** or choose a run in Requirements. Both use the Run_Monitoring Lightning tab with optional `c__runId` navigation state. The `aiRunWorkspace` component calls `AIRunController` and `AIRunMonitoringService`. The only mutation is cancellation through the existing AICancellationService, which enforces run and requirement edit access through the dispatcher. Confirmation explains the possibility of in-flight provider charges. The UI waits for Salesforce to report a terminal status.

The dashboard aggregates accessible workflow runs. The list uses a descending timestamp and ID cursor with 20 rows per page. Start date filters use the Salesforce user's local day. The dashboard covers all accessible workflow runs even when the list is filtered. Standalone or unlinked records are excluded. Search by requirement name or run identifier to locate a historical execution.

Run detail projects labels, agent keys, transition targets and limits from the saved workflow and context. The version key comes from the saved context. The workflow display name belongs to the linked immutable version. The agent display name is the accessible record's current name. Provider and configured model come from the frozen agent snapshot. The browser receives neither raw snapshots nor execution ownership tokens.

The timeline reads the newest 100 attempts and loads earlier pages using sequence and attempt number. The local timeline module groups by sequence and node ID, retains each retry, and shows the latest outcome separately. Reachability from the current snapshot node identifies possible future branches. Unvisited nodes never count toward a required total. A dispatched job may still be waiting in Salesforce's queue.

Attempt inspection checks the parent run and the step's Run__c in user mode. It returns plain text and selected metadata only. Known sensitive patterns are suppressed and errors use a restricted message set. Large artifacts return accessible ContentVersion metadata and open through Salesforce Files preview for download. The monitor never accepts a client-provided file ID for server-side retrieval. The current engine supports text agents without tool execution or structured output schemas.

Polling is limited to the selected active run. It refreshes every five seconds, or ten when waiting, with exponential backoff to 60 seconds after errors. A single in-flight request guard prevents overlap. Hidden tabs, route changes, disconnect and terminal states stop the timer. Selection and previously loaded attempts survive updates. List and dashboard aggregates refresh on opening, manual refresh and terminal transitions.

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

## Step 5.6 · Change proposals and controlled GitHub publication

The Developer tool loop captures validated proposals as Salesforce Files with the original file text and numeric repository identity. A revision-enabled approval binds the exact version and SHA-256 to the trusted run snapshot. AI_Approval__c.Git_State__c is the sole new field. AIGitBinding protects it and AIApprovalService records the assigned reviewer's decision. AIApprovalController exposes review and publication by approval ID. The same review component appears on the run approval attempt.

AIGitPublication is a separate Queueable with a finalizer. Approved publication checks access and the pinned target, creates a run-specific branch and builds Git objects before a non-force ref update. Job identity, phase and remote IDs persist between transactions. Only the publication worker may invoke the write transport. The seven objects, existing permission set, scheduler, read tools and credential configuration remain in place. See [publication, authorization and recovery](github-publication.md).

## Step 5.6.1 · Developer output and final approval

Agent Builder exposes GitHub Change Set on the existing output format picklist. The workflow snapshot includes this setting, the role and read grants. The tool loop validates the proposed JSON and saves the exact version on the Developer output. Downstream reviewers receive the proposal through previous outputs. An approval can name that upstream agent node through changeSetSourceNodeId even when revisions are disabled. Validation checks that every route to the approval requires the source to succeed. The gate requires a successful step, version and digest before binding. The existing publication worker remains the sole GitHub writer.

Step 5.6.2 validates the ordered revision chain against the prior approval manifest and completed attempts. Request Changes clears the active outputs along that chain, retains the target artifact for feedback and reruns each agent in sequence. The next approval binds the replacement. See [GitHub publication](github-publication.md).

## Step 5.7 GitHub pull requests

The workflow engine routes optional publishChanges and createPullRequest nodes through AIGitAction. AIGitPublication reuses the sealed approval and advances one Git Data phase per claimed transaction. AIGitPull uses the existing client for PR calls. The step File records creation and its output envelope tracks manual status refresh. The seven objects, permissions, Named Credential and recovery schedule stay unchanged. See [configuration, recovery and verification](github-pull-requests.md).

## Step 5.8 workflow safeguards

Existing run snapshots now carry proposal input versions for successful downstream agents. Approval checks those inputs on new publication runs. Git writes recheck the executing principal and completed gate. The same dispatcher can resume a publication phase or retry only a failed PR. Run inspection shows superseded attempts, receipts and source references. See [gap analysis, operating limits and verification](workflow-safeguards.md).

## Step 5.9 GitHub Actions

AICiConfig pins one reviewed test workflow in the protected project policy. AICiApi uses the existing Named Credential and client. AICiGate runs inside the existing claimed GitHub action, checks the sealed publication and optional PR, and stores a versioned result File for downstream consumers. Queueable handoffs and the existing recovery sweep handle waiting. AI summaries remain distinct from external conclusions. See [configuration, evidence and limits](github-actions.md).

## Step 5.9.1 approved corrective commits

AIRemediation records a bounded continuation in AIExecutionContext after verified CI failure. The existing agent path runs a separate analysis pass and a fresh proposal and review cycle. A new human approval seals the incremental artifact. AIGitPublication checks the previous verified publication and pins the original target separately from the current parent. AIGitPull verifies the original PR without creating another. AICiGate restarts discovery for the new commit. See [design, evidence, checkpoints and verification](remediation.md).

## Step 7.7 final approval and publication

AIPublicationGate derives readiness checks from the workflow snapshot, binds them to the approval and verifies saved evidence and Git content. It never writes to GitHub. AIGitPublication and AIGitPull call it when an approval opens, when it is decided, in every publication phase and when the pull request is checked. AIApprovalService compares the identity shown to the approver before recording the decision. The publication result is a Salesforce File. See [Step 7.7](sprint-7.md#step-77--final-approval-and-publication).
