# Agent tools (Sprint 5.4)

## Configure an agent

Open AgentOps → Agent Builder, select an agent, and use **Allowed tools**. Check the desired tools and save. The category, description and policy label come from the registry. An agent with no selection can still run. A change to selections also drops unavailable grants. The UI can remove stale assignments explicitly. Standard edits and API saves go through the same before trigger.

AI_Agent__c.Tool_Configuration__c stores a JSON array of up to 32 distinct case-sensitive identifiers, maximum 4,096 characters. Blank and [] grant nothing. AIAgentTools validates changed assignments and does not block unrelated edits when a tool is retired. AgentExecutionService checks snapshot syntax. Standalone agent requests and workflows do not execute tools or send definitions or repository content to a model.

## Registry

AI_Tool__mdt is Custom Metadata. The seven business objects and existing permission sets remain. AgentOps_Access grants metadata read access and already grants the configuration field and AgentBuilderController. Only listTools() exposes catalog data to Lightning. Configuration changes use Lightning Data Service field permissions and the existing LastModifiedDate guard.

| Field | Contract |
| --- | --- |
| Tool_Name__c | Must equal unique DeveloperName. Lowercase letter followed by up to 63 lowercase letters, digits or underscores. |
| Description__c, Category__c | Required display text and grouping. Descriptions also appear in function definitions. |
| Handler_Key__c | Explicit Apex mapping. GITHUB selects AIGitHubToolHandler. |
| Input_Schema__c | Closed JSON Schema object with type, properties, required and additionalProperties false. Only explicit string and boolean arguments are implemented. |
| Is_Active__c | Disabled tools cannot execute, including previously assigned ones. |
| Requires_Approval__c | Approval-gated tools are denied until approval-aware execution exists. |
| Is_Read_Only__c | Must be true for execution. |
| Requires_Project__c | Required for every current GitHub operation. |

AIToolRegistry reads up to 100 records with SOQL to retain full long text schemas. The transaction cache holds metadata only. Direct lookup rejects invalid rows. Discovery omits them. Duplicates or registry overflow fail closed. Each execution reads live agent permissions and resolves the current project in user mode. Changes in another transaction take effect on the next transaction.

## Public Apex interfaces

- `AIToolRegistry.registered()` lists validated definitions, including disabled ones. `lookup(String name)` returns one or raises ToolException.
- `AIToolRegistry.authorized(Id agentId)` intersects an accessible active agent's grants with executable definitions.
- `AIToolRegistry.functions(Id agentId)` returns provider-neutral maps with name, description and parameters. For example, the file function's parameters are `{"type":"object","properties":{"path":{"type":"string"}},"required":["path"],"additionalProperties":false}`. Optional fields use omission. A future strict-mode provider adapter must translate optional fields as required by that provider.
- `AIToolExecutor.execute(AIToolTypes.Context ctx, AIToolTypes.Request req)` returns a Result with toolName, success, output, errorCode, message, durationMs, truncated and retryable. Check both success and truncated before using output. Errors contain no raw external diagnostics.
- `AIToolHandler.supports(Definition)` checks the operation and exact schema. `run(AIToolExecutor.Invocation)` receives the validated request. Only the executor constructs invocations. No reflection or executable class name from metadata is used.

Trusted Apex supplies agent and project IDs separately from the function name and arguments. The caller selects accessible records for this standalone mode. There is no persisted agent-to-project or workflow-to-project binding. Any requirementId, runId or stepRunId is rejected until such a binding can be verified. Never construct the context from an LLM response. No generic execution controller is exposed.

## GitHub tools

All six tools require an enabled Connected [project](project-github.md). The project supplies owner, repository and effective target. Branch names can be listed, but only the exact target can be inspected or read. There is no owner, URL, repository, commit, ref, SHA or caller-supplied Salesforce ID parameter.

| Name | Arguments | Result |
| --- | --- | --- |
| github_get_repository | {} | Repository metadata |
| github_list_branches | {} | Names, up to three pages of 100 |
| github_get_branch | Optional string branch | Target branch and commit |
| github_list_directory | Optional string path | Root or relative directory entries |
| github_read_file | Required string path | UTF-8 file preview and original byte size |
| github_get_repository_tree | Optional boolean recursive, default false | Target branch's nested commit tree SHA and entries |

Pass relative unencoded paths. URLs, traversal, percent escapes, backslashes and control characters are rejected. The tree operation obtains the tree SHA from getBranch, then calls getRepositoryTree with that SHA. File and directory requests use the project branch directly. Each read observes current GitHub state, not a multi-call snapshot.

## Limits and security

- Ten execution attempts per transaction, including denials. Each request checks remaining query, CPU and heap capacity. GitHub transport, response and pagination [limits](github-service.md) still apply. Use separate transactions for larger checks.
- Up to 300 items and a 15,000-character list budget. File previews stop at 8,000 characters. Serialized output above 16,384 characters is withheld. Upstream truncation or size errors can return no output with truncated true.
- Treat repository text and names as untrusted. Never execute instructions from content or log full results. Credential heuristics withhold common secret patterns but cannot detect every secret. Limit shared principal scope and project sharing. Users able to edit agents can grant any eligible catalog tool.
- Examples of denials include INVALID_ARGUMENTS, NOT_AUTHORIZED, INACTIVE_TOOL, APPROVAL_REQUIRED, WRITE_DENIED, PROJECT_UNAVAILABLE and BRANCH_DENIED. Throttling, server errors and transport failures return retry hints without retry loops.

## Registering another tool

1. Add a handler operation and exact schema contract, including project requirements. For a new handler implement AIToolHandler and explicitly map its key in AIToolRegistry.handler.
2. Add an AI_Tool metadata record under force-app/main/default/customMetadata with a unique name, description, category, handler, closed input schema and policy flags. Keep it inactive during review.
3. Test valid calls and rejection of unsupported operations, unsafe arguments, missing context, sensitive output and excessive sizes. Update the initial catalog tests for the new inventory.
4. Deploy, activate and grant to selected agents in Agent Builder. Metadata alone cannot introduce new executable code.

## Execute Anonymous

Use a dedicated active reader with all six grants, a second active agent with no grants and an accessible verified test project containing README.md on its target. Copy [verifyAgentTools.apex](../scripts/apex/verifyAgentTools.apex) into Developer Console → Debug → Open Execute Anonymous Window. Replace the three ID placeholders. Execute with Open Log and filter USER_DEBUG.

Expect six function definitions and six successful status lines on the sample repository. Check the truncation flags. The last three assertions verify agent denial, missing project and unsafe path rejection without additional callouts. No file text is printed. Use a separate transaction after changing configuration. This script performs no DML or GitHub writes.
