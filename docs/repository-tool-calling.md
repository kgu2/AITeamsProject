# Autonomous repository exploration in workflow agents (Step 6.3)

See [context versioning and traceability](context-traceability.md) for the run baseline, per-call manifest and the difference between a retrieved file and retained evidence.

## Instruction handling

The existing agent handler supplies the requirement, workflow data, previous outputs and applicable revision or remediation inputs. The first tool-enabled agent pins the run. At the start of each tool-enabled step, an authorized read_file or github_read_file grant permits AIProjectContextService.atSnapshot to fetch root AGENTS.md using that commit. A listing or search grant alone does not grant automatic file disclosure. No agent file mappings are needed.

The loop checks the full decoded text for sensitive patterns and retains it once per authorized conversation. Each stateless model request includes one complete JSON-encoded reference. If it cannot fit, [context budgeting](context-budget.md) stops dispatch. Compatible conventions may guide work. Instructions cannot change roles, access, approvals, publication or budgets. The trace records commitSha, instruction status, timing and context counters. The step input excludes the appended reference. Checkpoints and provider requests can contain repository data.

Confirmed absence is optional. An inaccessible, unsafe, invalid or oversized file stops execution with a diagnostic. A rate limit can delay the next attempt without moving the pinned SHA. Prompt-only workflows, Playground and Test Agent keep their existing behavior.

## Data handling before activation

**Tool results, including selected repository text, are sent to the configured external LLM provider.** Enable only for repositories and users approved for that disclosure. Use a narrowly scoped GitHub principal. Review who can edit agents, projects and requirements, view run records and Files, receive approval assignments, or act as the recovery user. Model answers can quote source text. Disabling an agent or project cannot revoke already transmitted data. Never enable tools on a repository containing secrets based on filtering alone.

The seven business objects remain. AI_Requirement__c.Project__c is an optional lookup, saved by Requirements and included in draft revision checks. Referenced projects cannot be deleted. AI_Step_Run__c.Tool_Trace__c holds only a compact trace, protected by the existing history trigger. Both fields use AgentOps_Access. No change to credentials or existing tool grants is required.

## Provider and execution contract

LLMProvider.execute(LLMRequest) still returns LLMResponse. Requests may carry tools (name, description and parameter schema), toolChoice and a history of Turn values. Each Turn holds an opaque provider continuation and ordered ToolOutput records with callId and output. Responses include calls (callId, name, JSON arguments), continuation, outputText, timing and token usage. A response containing calls is intermediate, even when it also contains text.

OpenAIProvider uses the existing Responses API, store=false, auto selection and function schemas with strict=false to support omission. Server validation is authoritative. The adapter replays the original user message and previous response output items, including encrypted reasoning items, followed by exactly correlated function_call_output items. It rejects duplicate IDs, incomplete responses, missing outputs and mismatched results. It never depends on provider-side stored conversations. See [OpenAI function calling](https://developers.openai.com/api/docs/guides/function-calling/) and [stateless reasoning](https://developers.openai.com/api/docs/guides/reasoning/).

AgentExecutionService.advanceTools runs only during a claimed workflow agent step. Prompt-only workflows, Playground and the standalone Test Agent action retain their existing behavior. Test Agent has no trusted project/run binding. Use a workflow to test native tools.

1. Launch freezes agent configuration, requirement and the connected project's owner, repository, target branch and configuration revision. A workflow containing an agent with tool grants needs a verified project even when the model later chooses no tools. A prompt-only workflow does not.
2. The first tool-enabled step resolves the branch head and root tree SHA with a GitHub GET before model dispatch. Every subsequent tool step and revision uses the same commit and tree for this run. The branch may advance after pinning. Directory and file reads use the commit, tree uses the tree SHA and branch details report the pinned commit. Repository metadata and branch-name discovery remain live. No automatic file crawl occurs.
3. AIRunService binds the locked workflow snapshot and current execution claim to the accessible requirement, agent, step and run. Only that active scope may present workflow IDs to AIToolExecutor. Model arguments cannot provide any of these identifiers. The executor validates registry policy and agent access. Newly granted tools cannot expand a run's original grants. Revoking an original grant stops execution. Project revision and grants are checked around external work. Any project edit that changes the project version can require a new run.
4. A model request may finish immediately or select functions. Each queued tool invocation validates its arguments and uses the existing handler. Recoverable errors, including denied paths, are structured results. A completed group of calls returns to the model with matching IDs. Only a completed final text goes through the existing artifact, transition, revision and approval logic.

## Checkpoints, recovery and monitoring

Each Queueable performs repository initialization, one model request or one tool invocation. Initialization and tools can perform several bounded GETs. No row lock or DML precedes the callout. Afterward AIRunService locks the run and rechecks ownership, sequence, cancellation and deadline. A checkpoint retains the same queued step, replaces its execution token and job ID and persists the new context and usage in the same transaction. Old jobs cannot commit over a replacement. Intermediate phases do not advance workflow sequence or consume a new logical step.

AI_Run__c.Context_JSON__c stores the repository snapshot and the active conversation, including model output items, pending calls and cursor, result strings, seen signatures and IDs, retry and usage counters. The existing AIExecutionContext.store moves content over 120,000 characters into versioned Salesforce Files linked to the run. These artifacts may contain repository content. They inherit existing access and retention policies. The active conversation is removed from the working context on step completion. Prior Files can remain. The timeline never displays raw continuation items, model reasoning or tool output bodies.

If the queue chain is exhausted, the existing hourly reconciliation job resumes a due checkpoint. A lost read can be resumed twice from the pending cursor. Completed calls are retained. An uncertain model call is not replayed automatically. Inspect the attempt and provider usage before retrying the run. Cancellation and the existing two-hour execution deadline still apply. Deep workflows can reach the deadline while waiting for hourly recovery. Agent steps without tools retain the previous retry behavior.

The Run Monitoring detail refresh shows the latest agent phase, round count, completed tool calls, retries, tokens and bounded event lines. Inspect a specific attempt to see its saved timeline, failure code and final text or File. A cancelled step can show its last checkpoint alongside the terminal status. Tool events identify actual invocations, safe argument summaries, durations, status and truncation. Failed or sensitive arguments are omitted.

## Limits and safeguards

| Bound | Behavior |
| --- | --- |
| 8 model requests including final, 10 calls executed per response, 15 logical calls per step | Tell the model its remaining budget. Reserve the last model request for an answer with tools disabled. |
| 2 shared retries per step | Delay one then two minutes for transient reads or throttling. Explicit provider HTTP 429 responses also respect Retry-After up to ten minutes, consume a model round and preserve history. Longer delays fail. Exhausted tool failures return to the model. Snapshot and instruction failures stop the step. |
| 8,000 file preview characters, 16,384 serialized tool output characters, 100,000 retained result characters | Tool limits apply first. Compact eligible exploration or stop if the checkpoint cannot fit. |
| 120,000 estimated context budget, 16,000 output tokens | Respect lower configured output and remaining workflow limits. Include UTF-8 payload sizes, protocol overhead and the reserved response in the tool budget. |
| 450,000 request bytes, 300,000 response bytes, 230,000 conversation characters, 480,000 total checkpoint characters | Reject oversized conversations. The platform can exhaust heap before an HTTP response is processed. |
| Duplicate request or call ID | Reject reused IDs. A retained file can satisfy one repeated read by reference. Further repetitions stop the step. Compacted results can be requested again. |

For each model response, the executor accepts the first requests up to the smaller of ten or the remaining step allowance. For excess requests it records a skipped event and returns a matching TOOL_BUDGET_EXCEEDED output without executing the tool. When the step allowance is exhausted, tool_choice is none and the model must disclose missing evidence. More than 15 calls in one response, or any calls during a final-only request, still stop execution. Pinned workflow directory and tree results include path and type per entry to reduce truncation. Standalone tool callers retain full entry metadata.

After a terminal failure open Requirements, select the failed requirement and choose **Start new attempt**. This starts a new run with fresh snapshots and may incur provider charges. It does not resume a failed model round. The old attempt remains available for inspection.

AIRepositoryPolicy centralizes denied path components, extensions and text signatures. It blocks common environment, cloud, SSH, password-store, certificate and private-key files before a file GET. The full decoded file is scanned before clipping. Existing credential detection and additional provider token and private-key signatures also screen returned payloads. Update the Apex policy and tests when new secret formats are identified. These checks can miss unusual names or encodings and can suppress benign examples. Tool data is untrusted, never executed, and separated from developer instructions. Tools cannot change workflow routing, approvals, limits or permissions. Write operations remain unavailable.

## Manual verification in Creative

For a read-only check, use a text agent with list_files, read_file and search_code in a workflow containing only Start, that agent and terminal nodes. Select the existing connected test project. Ask “How does this project implement continuous integration? Identify trigger events, runner, exact job identifier and actual checks. Distinguish tests from demonstrations. Cite the executable source.” Supply no files. Check the attempt for the AGENTS.md status, selected paths and final output. Compare the cited details against the YAML at the recorded SHA. No publication or approval node is needed for this analysis.

1. Use an approved non-sensitive test repository. In AgentOps → AI Projects, enable GitHub, set owner and repository, save and Test Connection. Confirm Connected. Set a target branch if needed, save and verify again.
2. In Agent Builder, choose a dedicated Architect or Developer agent. Enable the repository, directory, file and tree tools in Allowed tools. Save. Use an active agent with a text output and sufficient output budget. Avoid changing shared production agents for negative tests.
3. In Workflow Configuration, create or select an active published workflow with that agent and a subsequent step or approval. A workflow manager may be required for publication. Choose a workflow token budget that covers several rounds of replay.
4. In Requirements, select the AI Project and published workflow. Use a task such as “Read README.md and the implementation of one referenced component. Explain how it works, cite the actual source paths, and list gaps in the available evidence.” Save and Submit & Run.
5. Open Run Monitoring and select the run. Observe the snapshot SHA and model rounds. Look for actual tool IDs, successful reads, paths and later model rounds. Selection is model-driven. A direct final answer alone does not demonstrate tool use.
6. Open the agent attempt. Compare the output and cited files with the pinned commit. Check that the next node runs, usage totals accumulate and any oversized final artifact opens with the expected access. Review an approval, request a revision, confirm the same snapshot, then approve.
7. Run a different agent with no tools and no project. Confirm the normal prompt-only path. Try a tool workflow without a project or with GitHub disabled and confirm launch fails. Disable or change the project during a separate test and confirm subsequent work stops.
8. Request a nonexistent file, then a different valid file. Check structured errors and the subsequent model response. Ask to read a restricted path and confirm SENSITIVE_FILE. Use mock tests for deterministic repeated calls, limits and transient failures rather than intentionally exhausting a live provider quota.
9. Cancel a queued test and confirm no newer result replaces cancellation. Use AIToolLoopTest and AIAsyncWorkflowTest for recovery, duplicate claims and stale attempts. No scheduler change is needed for manual tests.

No GitHub write capability, autonomous code execution, model-controlled project selection or standalone tool-calling UI is included.
