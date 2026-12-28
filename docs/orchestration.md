# AgentOps workflow execution

Use AIRunService.initialize(requirementId) with a visible AI Requirement that references an active published workflow. The caller must be able to update the requirement, read the workflow and agents, and create and maintain private execution records through AgentOps_Access or equivalent permissions. Only designated managers should receive AgentOps_Workflow_Manager alongside AgentOps_Access. The manager add-on grants only Manage_AI_Workflows. Use the Named Credential principal for model requests. Keep secrets out of prompts, requirements and workflow JSON.

## Starting and monitoring asynchronous execution

Initialize once per requirement and call AIWorkflowDispatcher.start(runId) in the same transaction. Repeated start calls on an active claim are ignored. A unique active requirement key prevents overlapping runs, and terminal history is preserved. Use the older AIOrchestrationEngine.processOne API only for isolated manual processing on an unscheduled run. Do not mix the two entry points.

Run the following commands from the DX project root. The live sample requires the active SOFTWARE_DEVELOPMENT family with the two sample agents. Each execution of the sample script creates a new synthetic requirement and makes billable provider requests. It lowers the run ceiling to at most 24,000 tokens.

```powershell
sf.cmd apex run -o agentops-dev -f scripts/apex/setupRecovery.apex
sf.cmd apex run -o agentops-dev -f scripts/apex/startSampleWorkflow.apex
sf.cmd data query -o agentops-dev -f scripts/soql/workflowRuns.soql
sf.cmd data query -o agentops-dev -f scripts/soql/workflowSteps.soql
sf.cmd data query -o agentops-dev -f scripts/soql/workflowJobs.soql
```

Filter monitoring results by run ID. Match Async_Job_Id__c to AsyncApexJob.Id. A completed job may have handled a provider error, so check the step outcome and terminal run status. Do not log prompts, model output or execution tokens.

## Transaction and ownership rules

1. Initialization snapshots the original inputs and sets a two-hour deadline. The dispatcher locks the run and records a dispatch job marker. The next Queueable locks the run again, verifies its marker and eligibility, and creates one Queued attempt with a random ownership token and the execution job ID. The job and records commit together.
2. The execution Queueable attaches a finalizer and reads the claim and frozen input. Only the agent handler sends HTTP. It uses the same synchronous provider and text-only safeguards as standalone execution. No database lock is assumed to survive a callout.
3. After evaluation the worker locks the run and rechecks status, node, sequence, key, token, job, cancellation and deadline. It updates the same attempt, stores artifacts, and applies usage and transitions. A successful end handler can set a Failed run outcome. The run and requirement reach terminal state together.
4. The dispatcher enqueues at most one child per worker. Root jobs request a stack limit of 16. At a chain or enqueue limit, Next_Execution_At__c makes the run eligible for the central scheduler. The run remains In Progress while queued or waiting. The key uses run ID, node ID, one-based sequence and attempt separated by colons. Retries do not advance the sequence.

## Retries and uncertain outcomes

HTTP 429, 500, 502, 503, 504 and recognized pre-connection failures qualify. The configured Max Retries defaults to two. The three-digit attempt field permits at most 999 total attempts. Delay starts at 60 seconds, doubles up to an hour and honors longer Retry-After seconds or HTTP dates. A worker schedules a delayed dispatch child when the wait fits within ten minutes and chain capacity remains. For longer waits and stack resets the hourly sweep can add up to an hour plus Salesforce queue time. An attempt that cannot fit before the deadline is not scheduled. At exhaustion the node follows its failure transition. Auth errors and invalid configuration do not retry. Structured schemas are disabled so there is no structured correction loop.

Use AICancellationService.cancel(runId) to revoke ownership, settle the requirement and run, and attempt to abort queued work. A running HTTP request may finish or incur costs. Late results are discarded. Database idempotency cannot guarantee exactly-once provider calls. Ambiguous transport failures block further agent calls. A lost execution or unhandled worker failure is terminal and may carry EXTERNAL_OUTCOME_UNKNOWN. Check provider usage before manually starting a new run.

## Recovery

The setup script installs one recurring job at the top of each hour. The scheduling user needs access to affected private records, field permissions, job visibility and provider principal access. Avoid assigning workflow management to ordinary execution users. The scheduler checks up to ten eligible runs per pass. It honors live jobs even after five minutes in queue, checks deadlines independently, and replaces a lost dispatch job once. It never blindly repeats an abandoned agent call. A failed finalizer leaves a claim for reconciliation. Review Apex Jobs and Scheduled Jobs if permissions, storage, org limits or validation rules prevent reconciliation.

## State and artifact storage

Context_JSON__c contains runId, requirement, currentNode, sequence (persisted steps), maxSteps, maxRetries, maxTokens, inputTokens, outputTokens, totalTokens, metadata and outputs keyed by node ID. Each output stores outcome and optional text or versionId. AIExecutionContext.load joins this state with Workflow_Snapshot__c and Agent_Config_Snapshot__c. A changed agent or archived workflow does not change an initialized run. Keep referenced Salesforce Files versions available. More than 32000 characters of output text uses a ContentVersion. Serialized artifacts above 120000 characters use a JSON contentVersionId reference. Artifacts above 500000 characters are rejected. Synchronous Apex heap limits may constrain smaller artifacts.

The start node may set config.maxTokens (integer, 1 through 100000000, default 100000). Before dispatch the handler subtracts recorded usage, estimated prompt and instruction costs, and 256 overhead tokens. It estimates one token per two ASCII characters rounded up, with a higher reserve for multibyte text. Output is limited by both the remaining allowance and agent cap. Fewer than 16 remaining output tokens blocks dispatch. TOKEN_BUDGET includes the figures used for the decision. This heuristic can overestimate or underestimate actual usage, especially for dense code or unusual text. Provider usage is checked again after the call. An overrun stops the workflow but can still incur charges. Max Steps includes start and end.

Workflow prompts include one JSON envelope containing the requirement and previousOutputs keyed by node ID. Template slots point to this data. projectContext points to the requirement's Additional_Context__c, and legacy slots direct the model to available outputs. Standalone agent template expansion is unchanged. A revision includes one separate prior deliverable and the human feedback. Previous output is untrusted data in the user message. Only text agents without tools or output schemas are supported. Decisions never evaluate generated text.

Credential checks scan 8192-character windows with normalized separators and 96 characters of overlap. PROMPT_SIZE and PROMPT_POLICY identify local rejection before dispatch. REGEX_LIMIT_OUTCOME_UNKNOWN indicates the finalizer observed a regex limit on an agent job. As with EXTERNAL_OUTCOME_UNKNOWN, check provider records before starting another run. Never automatically replay a call with an uncertain outcome.

## Decision contract

```json
{
  "id": "priority",
  "type": "decision",
  "label": "High priority?",
  "config": {"path":"requirement.priority","operator":"equals","value":"High"},
  "transitions": {"match":"urgent", "otherwise":"normal"}
}
```

Use equals or notEquals with an exact string or numeric value. greaterThan and lessThan require numbers. exists omits value and tests non-null presence. Missing operands for other operators stop execution.

- String paths include requirement.priority, requirement.description, requirement.acceptanceCriteria, requirement.additionalContext and outputs.NODE_ID.outcome. Output IDs in paths accept letters, digits, underscores and hyphens. Only engine-generated outcomes are accessible.
- Numeric paths include sequence, usage.totalTokens, usage.inputTokens and usage.outputTokens.
- Both named transitions are mandatory. See [approval gates](approvals.md) for the approved edge. Action and external_job remain unsupported.

## Development verification

Run AIAsyncWorkflowTest and AIOrchestrationTest for isolated mocked two-agent lifecycles. To verify manually without model charges, publish a start to end test definition, select it on a test requirement, initialize the run, then execute processOne twice in separate anonymous Apex transactions. Inspect AIRunService.state(runId), both related step records and the requirement. For an agent workflow, processing an agent node outside tests can incur provider charges. For automated execution use the dispatcher above.
