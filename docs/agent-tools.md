# Agent tools

## Configure an agent

Open AgentOps → Agent Builder, select an agent, and use **Allowed tools**. Check the desired tools and save. The category, description and policy label come from the registry. An agent with no selection can still run. A change to selections also drops unavailable grants. The UI can remove stale assignments explicitly. Standard edits and API saves go through the same before trigger.

AI_Agent__c.Tool_Configuration__c stores a JSON array of up to 32 distinct case-sensitive identifiers, maximum 4,096 characters. Blank and [] grant nothing. AIAgentTools validates changed assignments and does not block unrelated edits when a tool is retired. AgentExecutionService checks snapshot syntax. Standalone agent requests remain prompt-only. [Tool-enabled workflows](repository-tool-calling.md) can send repository data to the external model provider.

## Validation requests

The project-scoped `request_validation` grant accepts one operation ID. It records a request for the workflow's approved validation phase or reads a recorded result. It never invokes a shell or dispatches an Actions run directly. See [Step 7.3](sprint-7.md) for policy syntax, supported adapters and limits.

## Registry

AI_Tool__mdt is Custom Metadata. The seven business objects and existing permission sets remain. AgentOps_Access grants metadata read access and already grants the configuration field and AgentBuilderController. Only listTools() exposes catalog data to Lightning. Configuration changes use Lightning Data Service field permissions and the existing LastModifiedDate guard.

| Field                       | Contract                                                                                                                                              |
| --------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------- |
| Tool_Name__c                | Must equal unique DeveloperName. Lowercase letter followed by up to 63 lowercase letters, digits or underscores.                                      |
| Description__c, Category__c | Required display text and grouping. Descriptions also appear in function definitions.                                                                 |
| Handler_Key__c              | Explicit Apex mapping. GITHUB selects AIGitHubToolHandler.                                                                                            |
| Input_Schema__c             | Closed JSON Schema object with type, properties, required and additionalProperties false. Only explicit string and boolean arguments are implemented. |
| Is_Active__c                | Disabled tools cannot execute, including previously assigned ones.                                                                                    |
| Requires_Approval__c        | Approval-gated tools are denied until approval-aware execution exists.                                                                                |
| Is_Read_Only__c             | Must be true for execution.                                                                                                                           |
| Requires_Project__c         | Required for every current GitHub operation.                                                                                                          |

AIToolRegistry reads up to 100 records with SOQL to retain full long text schemas. The transaction cache holds metadata only. Direct lookup rejects invalid rows. Discovery omits them. Duplicates or registry overflow fail closed. Each execution reads live agent permissions and resolves the current project in user mode. Changes in another transaction take effect on the next transaction.

## Public Apex interfaces

- `AIToolRegistry.registered()` lists validated definitions, including disabled ones. `lookup(String name)` returns one or raises ToolException.
- `AIToolRegistry.authorized(Id agentId)` intersects an accessible active agent's grants with executable definitions.
- `AIToolRegistry.functions(Id agentId)` returns provider-neutral maps with name, description and parameters. For example, the file function's parameters are `{"type":"object","properties":{"path":{"type":"string"}},"required":["path"],"additionalProperties":false}`. Optional fields use omission. A future strict-mode provider adapter must translate optional fields as required by that provider.
- `AIToolExecutor.execute(AIToolTypes.Context ctx, AIToolTypes.Request req)` returns a Result with toolName, success, output, errorCode, message, durationMs, truncated and retryable. Check both success and truncated before using output. Errors contain no raw external diagnostics.
- `AIToolHandler.supports(Definition)` checks the operation and exact schema. `run(AIToolExecutor.Invocation)` receives the validated request. Only the executor constructs invocations. No reflection or executable class name from metadata is used.

Trusted Apex supplies agent and project IDs separately from the function name and arguments. Standalone callers select accessible records. Workflow identifiers must match the active execution claim, requirement, project and agent snapshot. Never construct the context from an LLM response. No generic execution controller is exposed.

## GitHub tools

All nine tools require an enabled Connected [project](project-github.md). The project supplies owner, repository and effective target. Branch names can be listed, but only the exact target can be inspected or read. There is no owner, URL, repository, commit, ref, SHA or caller-supplied Salesforce ID parameter.

| Name                       | Arguments                                   | Result                                                   |
| -------------------------- | ------------------------------------------- | -------------------------------------------------------- |
| list_files                 | Optional string path                        | Commit SHA and direct child paths and types              |
| read_file                  | Required string path                        | Commit SHA and UTF-8 file preview with blob SHA          |
| search_code                | Required string query, optional string path | Commit SHA, file count and bounded path and line matches |
| github_get_repository      | {}                                          | Repository metadata                                      |
| github_list_branches       | {}                                          | Names, up to three pages of 100                          |
| github_get_branch          | Optional string branch                      | Target branch and commit                                 |
| github_list_directory      | Optional string path                        | Root or relative directory entries                       |
| github_read_file           | Required string path                        | UTF-8 file preview and original byte size                |
| github_get_repository_tree | Optional boolean recursive, default false   | Target branch's nested commit tree SHA and entries       |

Pass relative unencoded paths. URLs, traversal, percent escapes, backslashes and control characters are rejected. Workflow file, directory and tree operations use the pinned run snapshot. Outside workflows, the original github_read_file and github_list_directory use the configured branch directly. The three exploration tools resolve the branch to an exact commit for each standalone invocation and return that SHA.

## Limits and security

- Ten execution attempts per transaction, including denials. Each request checks remaining query, CPU and heap capacity. GitHub transport, response and pagination [limits](github-service.md) still apply. Use separate transactions for larger checks.
- Up to 300 items and a 15,000-character list budget. File reads stop at 20,000 characters, or 8,000 when several long files in one batch would not fit. Serialized output above 45,000 characters for a file, or 16,384 for other results, is withheld. Upstream truncation or size errors can return no output with truncated true.
- Treat repository text and names as untrusted. Never execute instructions from content or log full results. Credential heuristics withhold common secret patterns but cannot detect every secret. Limit shared principal scope and project sharing. Users able to edit agents can grant any eligible catalog tool.
- Examples of denials include INVALID_ARGUMENTS, NOT_AUTHORIZED, INACTIVE_TOOL, APPROVAL_REQUIRED, WRITE_DENIED, PROJECT_UNAVAILABLE and BRANCH_DENIED. Throttling, server errors and transport failures return retry hints without retry loops.

## Registering another tool

1. Add a handler operation and exact schema contract, including project requirements. For a new handler implement AIToolHandler and explicitly map its key in AIToolRegistry.handler.
2. Add an AI_Tool metadata record under force-app/main/default/customMetadata with a unique name, description, category, handler, closed input schema and policy flags. Keep it inactive during review.
3. Test valid calls and rejection of unsupported operations, unsafe arguments, missing context, sensitive output and excessive sizes. Update the initial catalog tests for the new inventory.
4. Deploy, activate and grant to selected agents in Agent Builder. Metadata alone cannot introduce new executable code.

## Execute Anonymous for the original six tools

See [repository exploration](repository-exploration.md) for the three Step 6.2 tools and their verification script.

Use a dedicated active reader with all six grants, a second active agent with no grants and an accessible verified test project containing README.md on its target. Copy [verifyAgentTools.apex](../scripts/apex/verifyAgentTools.apex) into Developer Console → Debug → Open Execute Anonymous Window. Replace the three ID placeholders. Execute with Open Log and filter USER_DEBUG.

Expect six function definitions and six successful status lines on the sample repository. Check the truncation flags. The last three assertions verify agent denial, missing project and unsafe path rejection without additional callouts. No file text is printed. Use a separate transaction after changing configuration. This script performs no DML or GitHub writes.
