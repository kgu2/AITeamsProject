# Processing a workflow one node at a time

Use AIRunService.initialize(requirementId) with a visible AI Requirement that references an active published workflow. The caller must be able to update the requirement, read the workflow and agents, and create and maintain private execution records through AgentOps_Access or equivalent permissions. Workflow management remains separate. Use the Named Credential principal for model requests. Keep secrets out of prompts, requirements and workflow JSON.

## Transaction boundaries

1. Initialize and commit. Requirement locking and a unique Active_Requirement__c value allow one active run per requirement. A terminal run releases the key. Later executions create independent history.
2. In a fresh transaction call AIOrchestrationEngine.processOne(runId) once. A handler consumes the frozen snapshots and produces an AINodeResult. Only the agent handler performs HTTP. No step or run changes are written before that call.
3. The service locks the run after evaluation, checks the sequence and cancellation flag, and saves the step, artifacts, context and status atomically. A stale caller cannot overwrite more recent progress. Concurrent calls may still spend tokens twice. Serialize dispatch until Step 3.4 implements claims and recovery.
4. Repeat in a separate transaction for each remaining node. Stop on Completed, Failed or Cancelled. AIRunService.requestCancellation(runId) sets a flag. The next invocation finalizes cancellation. A result already in flight may be recorded before cancellation.

Run status moves from In Progress to a terminal status. Steps are inserted once with Completed or Failed status. Step status describes handler success. A successfully evaluated Failed end node terminates the run as Failed. The key is run ID, one-based sequence and attempt number separated by colons. Attempt is 1 until retry scheduling exists. An agent failure follows the configured failure transition. Invalid routing and limit violations fail closed. Persistence or access exceptions roll back state changes and require operator attention.

## State and artifact storage

Context_JSON__c contains runId, requirement, currentNode, sequence (persisted steps), maxSteps, maxRetries, maxTokens, inputTokens, outputTokens, totalTokens, metadata and outputs keyed by node ID. Each output stores outcome and optional text or versionId. AIExecutionContext.load joins this state with Workflow_Snapshot__c and Agent_Config_Snapshot__c. A changed agent or archived workflow does not change an initialized run. Keep referenced Salesforce Files versions available. More than 32000 characters of output text uses a ContentVersion. Serialized artifacts above 120000 characters use a JSON contentVersionId reference. Artifacts above 500000 characters are rejected. Synchronous Apex heap limits may constrain smaller artifacts.

The start node may set config.maxTokens (integer, 1 through 100000000, default 100000). The agent reserves UTF-8 prompt and instruction bytes plus 256 for input and overhead, then limits output by remaining budget and the agent cap. This conservative estimate is not a provider billing guarantee. Successful calls must report usage. Unreported costs of failed requests are unknown. Max Steps includes start and end.

Templates receive requirement JSON, projectContext, previousOutputs and available node IDs. Other legacy slots receive the labelled previous output map. Previous output is untrusted data in the user message. Only text agents without tools or output schemas are supported. Decisions never evaluate generated text.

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
- Both named transitions are mandatory. Approval, action and external_job remain unsupported.

## Development verification

Run AIOrchestrationTest for an isolated mocked two-agent lifecycle. To verify manually without model charges, publish a start to end test definition, select it on a test requirement, initialize the run, then execute processOne twice in separate anonymous Apex transactions. Inspect AIRunService.state(runId), both related step records and the requirement. For an agent workflow, processing an agent node outside tests can incur provider charges. No scheduler starts automatically.
