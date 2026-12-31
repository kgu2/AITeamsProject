**Current sprint: 7 — Autonomous execution and publication, not closed.** Steps 7.1 through 7.7 are implemented and deployed to agentops-dev. Live final approval and publication are still open. See the [Sprint 7 review](docs/SPRINT_7_REVIEW.md). Sprint 5 also awaits manual acceptance. See the [Sprint 5 review](docs/SPRINT_5_REVIEW.md) for evidence and open tests. Formal acceptance of Sprints 3 and 4 is still open in their [own](docs/SPRINT_3_REVIEW.md) [reviews](docs/SPRINT_4_REVIEW.md). Checked items are implemented and tested. Notes mark anything not verified live.

# Architecture and scope

Salesforce LWC/SLDS hosts the UI. Apex implements LLM providers, agent execution and a custom record-driven orchestration engine. Queueable Apex handles asynchronous work. Named Credentials authenticate OpenAI and GitHub. GitHub Actions supplies external CLI, testing and execution. No Python, LangGraph or separate database is required for the MVP. Use a personal Developer Edition org, synthetic data and a dedicated private repository. No automatic merge or production deployment.

# Simplified data model

| Object | Introduced | Purpose |
| - | - | - |
| AI_Agent__c | Sprint 2 | Instructions, provider, model, allowed tool keys JSON, limits |
| AI_Run__c | Sprint 2 | Overall status, context, current node, budget |
| AI_Step_Run__c | Sprint 2 | Agent/step attempts, output, errors, job references |
| AI_Workflow__c | Sprint 3 | Versioned immutable published workflow JSON |
| AI_Requirement__c | Sprint 3 | Business requirement and acceptance criteria |
| AI_Approval__c | Sprint 4 | Assigned reviewer, decision, feedback, artifact version |
| AI_Project__c | Sprint 5 | Repository, target environment and policies |

Use Custom Metadata for tool registry/provider defaults, Salesforce Files for large artifacts, JSON for transitions and tool assignments, GitHub for code and test logs, Platform Events for notifications only. Do not add the nine deferred objects unless a demonstrated need arises.

# Sprint 1 — Foundation and LLM integration

- [x] Create personal Developer Edition org and install/check Salesforce CLI, Git and VS Code.

- [x] Initialize Salesforce DX project and private agentops repository.

- [x] Authenticate org and deploy AgentOps Lightning app and single permission set.

- [x] Set up separately billed OpenAI API project, budget alerts, External Credential and Named Credential.

- [x] Implement LLMProvider, OpenAIProvider, LLMRequest, LLMResponse and LLMService.

- [x] Build aiPlayground LWC and Apex controller; display response, usage and errors.

- [x] Write HttpCalloutMock tests for success, malformed response, authentication failure and rate limits.

- [x] Deploy and demonstrate live prompt response; commit source without secrets.\
  **Exit:** Prompt submitted in Salesforce returns a real model response. No custom objects required yet; persistent logging starts in Sprint 2.

## Step 4 verification — 2026-12-25

All seven local Apex sources matched `agentops-dev` after deployment `0Afaj00000wIn8wCAC`. The baseline passed 4/4 tests. Post-deployment run `707aj00001d31kX` passed 6/6 mock tests with 117/117 executable lines covered (LLMService 18/18, OpenAIProvider 99/99). The provider distinguishes token exhaustion, filtering, missing text, malformed responses, HTTP errors and callout failures without including raw payloads in diagnostics.

For Step 5, call `LLMService.execute(LLMRequest)` with provider, model and prompt. No model or token cap defaults are set in Apex. The examples use different settings (`hello.apex` uses 2,000 tokens and `llmSmokeTest.apex` uses 512). The developer reported live success after increasing the token cap. This verification used mocks only.

## Step 5B — AI Playground controller

Deployment `0Afaj00000wJ15RCAS` to `agentops-dev` succeeded. Run `707aj00001d3M7b` passed all 5 controller and 6 framework mock tests with 172/172 executable lines covered. No live requests were made.

Call `AIPlaygroundController.executePrompt` imperatively with `userPrompt` (required, up to 32,000 characters), `systemPrompt` (up to 8,000), `model` (default `gpt-6-luna`), `maxOutputTokens` (16–8,192, default 2,000), `temperature` and `topP`. Send null for unused options. Sampling controls are limited to the alternative `gpt-4.1-mini`, [scheduled for retirement on January 14, 2027](https://developers.openai.com/api/docs/deprecations).

`AIPlaygroundResponse` exposes outputText, model, inputTokens, outputTokens, totalTokens, durationMs and status. Treat missing token counts as unavailable. Display handled errors from `error.body.message`.

Deployment `0Afaj00000wIvo2CAC` granted `AIPlaygroundController` access through `AgentOps_Admin`. Verified the deployed class grant, existing OpenAI principal access, application visibility and development user assignment in `agentops-dev`.

## Step 5C — AI Playground LWC

Deployment `0Afaj00000wJ1i9CAC` to `agentops-dev` succeeded with 4/4 components and 11/11 mocked Apex tests. Retrieved metadata confirmed Home followed by AI Playground, the `aiPlayground` tab binding, and `AgentOps_Admin` tab visibility, controller access and OpenAI principal access.

The responsive component uses the Step 5B contract and defaults. It shows temperature only for the sampling model, renders output as plain text and keeps prompts in component memory only. Reset clears the current prompts, output and settings.

All 7 Jest tests and ESLint passed. The repository Jest runner (3.1.2) reports an API 60 mismatch. An isolated rerun with Salesforce Jest 7.9.0 passed at API 67. No dependencies were changed in the manifest. Browser layout, actual clipboard permissions and a live prompt from the tab remain unverified.

# Sprint 2 — Agent framework

- [x] Step 1 — Deploy AI_Agent__c, layout, validation, list views, app navigation and permissions.

Deployment `0Afaj00000wJ3LlCAK` on 2026-12-25 succeeded in `agentops-dev` (24 components, 11/11 mocked Apex tests). The Lightning UI API returned Home, AI Playground and AI Agents. Verified six layout sections, three list views, private sharing, reporting and history. User-mode draft creation, read and activation passed. Rollback checks rejected missing activation settings, invalid keys and nonpositive limits. Zero agent records remained.

Renamed the sole permission set in place from `AgentOps_Admin` to `AgentOps_Access`. Assignment and permission set IDs were preserved. In any other org with the old name, rename it before deployment to avoid a duplicate. The set grants create, read and edit subject to sharing. The required key is automatically accessible.

Leave model and token overrides blank for future default resolution. LLMService requires a resolved model. Temperature is omitted because the default Playground model rejects sampling controls. Output schema and tool configuration are placeholders only.

Playground Jest passed 7/7 with the existing API 60 versus 67 runner diagnostic. Browser checks with a non-admin and a live Playground prompt were not repeated in Step 1.

- [x] Step 2 — Execute one saved agent synchronously through LLMService.

`AgentExecutionService.execute(Id, String, Map<String,String>)` and `executeByKey(String, String, Map<String,String>)` return LLMResponse. These implement the planned AIAgentExecutor role. Both read private agent records with sharing and WITH USER_MODE. Call before any transaction DML. No retries or persistence.

`PromptTemplateService.resolve(String, Map<String,String>)` implements the planned AIPromptBuilder substitution. Use case-sensitive `{{name}}` identifiers beginning with an ASCII letter or underscore, followed by letters, digits or underscores. Values are literal and inserted once. Missing or null values fail. Blank templates pass through unchanged. Execution uses the direct prompt only when the template is blank. Supply explicit variables otherwise. System instructions are literal.

The service uses the Playground defaults (`gpt-6-luna`, 2,000 output tokens) for blank overrides because LLMService has no defaults. Keep these aligned if the Playground changes. Only OpenAI text output is supported. JSON, populated schemas and tool configuration fail before callout.

Deployment `0Afaj00000wJ4hdCAC` passed 20/20 tests. Independent run `707aj00001d3Uj6` passed 20/20 with 99% run coverage. Deployment coverage was 51/53 lines for AgentExecutionService and 18/18 for PromptTemplateService. One live synthetic key-based request with a template and default settings returned the expected marker. Deleted the temporary agent and verified zero matches.

- [x] Step 3 — Build Agent Builder for configuration, prompts and provider/model settings.

`AgentBuilderController.listAgents(search, afterName, afterId)` uses user-mode name search ordered by name and ID. Pages display 50 summaries. The editor uses LDS and UI API metadata, optional fields and LastModifiedDate conflict checks. Existing keys are locked in the builder. Clones start inactive with an empty key. Text is the only executable output format. Keep schemas and tools empty for execution.

Deployment `0Afaj00000wJ5dhCAC` succeeded with 6 components and 22/22 Apex tests, including minimum-access user and private sharing checks. Controller coverage was 18/18 lines. Verified Agent Builder navigation, tab binding, AgentOps_Access grants and zero agent records. Jest passed 11 builder and 7 Playground tests with 89.72% builder JS line coverage. ESLint passed. The installed Jest runner still reports API 60 versus 67. Browser layout and interactive non-admin checks remain manual.

- [x] Step 4 — Preview and execute saved agents in Agent Builder.

Select a saved active agent with no pending edits and choose Test Agent. The embedded `agentTester` uses the builder’s variable detector. Named answers and direct input stay in component memory. A static template requires no input. Preview and execution each reload the saved configuration through `AgentExecutionService.prepare` in user mode. Preview returns system and resolved user prompts without a callout. Execution uses `AgentExecutionService.execute` and returns `AIPlaygroundResponse`. Incomplete responses surface as handled provider errors. No runs or results are saved.

Deployment `0Afaj00000wJ6EnCAK` succeeded with six components and 26/26 Apex tests. Coverage was 30/31 lines for AgentTestingController and 55/57 for AgentExecutionService. Verified the AgentOps_Access class grant, existing tabs, object permissions and credential principal. Jest passed 25/25 tests with 100% tester and 90.44% builder JavaScript line coverage. ESLint passed. The existing Jest API 60 versus 67 diagnostic remains.

Live controller smoke passed with zero preview callouts and one execution callout. The response combined a saved instruction prefix and the supplied marker exactly. The existing test agent was inactive and left unchanged. Deleted the temporary synthetic agent and confirmed zero matching records. Browser layout, clipboard permissions and interactive testing as a non-admin remain manual checks.

- [x] Step 5 — Seed and verify five active text agents. See [core agent setup, templates and manual input mapping](docs/core-agents.md).

The insert-only script created five records in `agentops-dev` with zero failures. Rerunning skipped all five with unchanged timestamps. A rolled-back test preserved a customized inactive Developer record. All five configurations matched the requested prompts and budgets. AgentBuilderController returned all five and AgentTestingController resolved each template with zero preview callouts. Browser rendering was not checked.

Run `707aj00001d4IVr` passed 26/26 Apex tests with 99% run coverage. All 25 Jest tests passed with the existing API version diagnostic. One live Business Analyst library renewal request completed on `gpt-6-luna` with 573 output tokens, 721 total tokens and 6,036 ms duration. The earlier incomplete response did not recur on this input. Other agents were previewed only.

### Remaining original Sprint 2 work

Unchecked items below are still open. Later sprints delivered the rest.

- [x] Create AI_Run__c and AI_Step_Run__c.

- [x] Implement Queueable agent execution and an allowlisted tool registry. Delivered as AIWorkflowExecutionQueueable and AIToolRegistry.

- [ ] Add read-only describe and restricted query tools; enforce CRUD/FLS and sharing. Not built. Current tools read GitHub only.

- [x] Persist model/tool iterations and token usage; enforce iteration and cost limits. Limits are token based, not currency based.

- [ ] Configure BA and Architect agents with structured outputs. Both agents work with text output. Only Developer is structured.

- [x] Test invalid tool arguments, unauthorized tools and iteration exhaustion. Covered by AIToolTest and AIToolLoopTest.\
  **Exit:** Configurable agent executes a tool and produces a persisted result.

# Sprint 3 — Custom orchestration

- [x] Create AI_Workflow__c and AI_Requirement__c.

- [ ] Define JSON graph schema: start, agent, approval, decision, action, external job and end nodes; named outcomes and bounded loops.

- [x] Implement AIOrchestrationEngine, AITransitionService, AIWorkflowValidator and AIRunService.

- [x] Persist immutable published workflow and agent configuration snapshots for each run.

- [x] Implement sequential Queueable dispatch, transaction boundaries, idempotency, locking, retry limits and cancellation.

- [x] Build the requirement submission workspace and execution history (Step 3.6).

- [x] Build the run monitoring workspace (Step 3.7). See docs/IMPLEMENTATION_STATUS.md for verification limits.

- [ ] Complete end-to-end verification of BA → Architect execution, failure routing and recovery (Step 3.8).\
  **Exit:** A requirement triggers two agents and records their execution history.

# Sprint 4 — Human approvals

- [x] Create AI_Approval__c and approval service.

- [x] Build approval workspace with artifact preview, approve, request changes and reject actions.

- [x] Pause workflow without holding a transaction open; resume from persisted state.

- [x] Verify assigned reviewer, bind decisions to artifact version, prevent duplicate decisions and audit feedback.

- [x] Route requested changes to Architect and enforce bounded revision cycles. Verified live in RUN-000024.\
  **Exit:** Requirement → BA → Architect → human approval → resume works across sessions. MVP 1 complete.

# Sprint 5 — GitHub integration

- [x] Step 5.9.1 implement [bounded human-approved CI remediation](docs/remediation.md) on the original PR.
- [ ] Verify corrective publication in an explicitly authorized isolated repository.

- [x] Create AI_Project__c and restricted GitHub credential; use dedicated repository.

- [x] Implement GitHubService for tree/file retrieval, feature branches, atomic multi-file commits and diffs.

- [x] Configure Developer Agent with approved design and repository context.

- [x] Validate file paths and restrict write permissions.

- [ ] Confirm branch protection on main in GitHub. AgentOps never writes to main.

- [x] Store branch and commit SHA on execution records; handle duplicate requests and conflicts.\
  **Exit:** Agent generates a small Salesforce feature on an isolated branch. Live evidence so far is a documentation file, not a Salesforce feature.

- [ ] Pass Sprint 5 [manual acceptance](docs/SPRINT_5_REVIEW.md#manual-test-script).

# Sprint 6 — Automated testing and retries

- [ ] Configure trusted GitHub Actions workflow with Salesforce CLI authentication to isolated test org.

- [ ] Add metadata validation, Apex tests and Salesforce Code Analyzer; add Playwright where useful.

- [ ] Implement workflow dispatch, correlation ID, authenticated result callback and timeout reconciliation.

- [ ] Store job references on Step Run and test artifacts in GitHub/Files.

- [ ] Route deterministic test failures to Developer with bounded retries; prevent untrusted generated code from accessing privileged secrets.\
  **Exit:** Real test results drive workflow routing and a failed implementation can be revised and retested.

# Sprint 7 — Review and automated PRs

- [x] Configure Reviewer agents; capture findings and PR summary. The PR summary is built from verified evidence, so no Release agent is used.

- [x] Add implementation approval bound to the exact tested implementation: base commit, patch hash and expected tree. The commit is created after approval and compared with them.

- [x] Implement idempotent GitHub PR creation and status tracking. The Step 7.7 path is not yet verified live.

- [ ] Enforce required checks and branch protection; human merge only. AgentOps enforces its own checks and never merges. The sandbox main branch has no protection rule in GitHub.

- [ ] Demonstrate requirement-to-PR flow with audit trail.\
  **Exit:** A tested, reviewed and human-approved feature produces a GitHub PR. MVP 2 complete.

# Sprint 8 — Visual workflow builder

- [ ] Build basic record-based editor first, then LWC SVG canvas with node palette, connectors and properties panel.

- [ ] Support agent, approval, decision, action and external job nodes.

- [ ] Save/load JSON, clone workflows, validate missing/unreachable nodes and unbounded cycles.

- [ ] Publish immutable versions; keep running workflows on their original version.

- [ ] Build agent builder and execution overlay.\
  **Exit:** Administrator configures and executes a new workflow without changing Apex.

# Sprint 9 — Hardening and advanced features

- [ ] Add recovery/reconciliation, observability, usage budgets and retention policies.

- [ ] Test prompt injection resistance, least privilege, callback replay protection and concurrency.

- [ ] Add evaluation datasets and measure output quality, cost and latency.

- [ ] Add optional RAG, additional providers, MCP adapter and Platform Event UI updates.

- [ ] Document architecture, demo and deployment instructions.\
  **Exit:** Reliable portfolio demonstration with documented limitations.

# Working agreements

Work one sprint at a time; mark tasks complete only after verification. Keep credentials out of source control and logs. Prefer small commits and tests. Security and recovery basics belong in the sprint introducing the capability, not only Sprint 9. Sprint lengths are not committed; adjust based on availability. The plan is a design baseline, not a deployed system.
