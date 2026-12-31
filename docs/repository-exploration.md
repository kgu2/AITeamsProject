# Step 6.2 repository exploration

Grant the desired tools in Agent Builder under **Allowed tools**. No file selection is necessary. Only enable these grants for repositories approved for disclosure to the configured provider. [Workflow execution](repository-tool-calling.md) already supports iterative model calls. Agents with existing grants keep them. A new run captures any changed assignments. Developer change sets require read_file or github_read_file. An explicit successful listing, tree or file read is still required before a proposal.

## Contract

Use the existing [executor](agent-tools.md). Each input is a closed JSON object. All parameters are strings. A successful output includes commitSha. The outer result carries success, truncated, retryable, errorCode, message, toolName and durationMs. Failed calls have null output.

| Tool        | Example input                             | Output beside commitSha                                                                                                                            |
| ----------- | ----------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------- |
| list_files  | `{}` or `{"path":"src"}`                  | entries array of objects with path and type                                                                                                        |
| read_file   | `{"path":"src/Order.cls"}`                | file with path, type, sha (blob), size (bytes), encoding and content                                                                               |
| search_code | `{"query":"calculateTotal","path":"src"}` | filesScanned and matches array. Each match has path and kind (path or content). Content matches also carry the first matching 1-based line number. |

Workflow invocations use the existing execution claim, project revision, commit and root tree. Standalone executor calls resolve the verified branch once per invocation using the same head validation as Step 6.1. Compare commitSha across standalone calls because the branch may advance. Step 6.3 loads root AGENTS.md at the pinned commit for workflow agents with file-read access. All repository text and names are untrusted. They cannot grant permissions, approve actions or change publication policy.

## Search and limits

GitHub indexed code search cannot guarantee a specific commit. The handler uses only GitHub GET requests. With path omitted or empty, search uses the recursive Git tree for the pinned tree SHA and checks the returned SHA. With a directory path it uses the Contents API at the commit and considers direct files only. Use "/" for direct root files. For a large or incomplete tree, narrow to a directory with list_files and retry there.

Search compares a case-insensitive literal of 1–128 characters against allowed paths. It prioritizes path matches, then takes remaining candidates in API order. It attempts up to five file reads at the same commit and reports the first matching line per scanned file. It never returns snippets. A truncated search cannot establish absence. Binary, oversized and sensitive text are skipped during scanning and mark coverage incomplete. Restricted paths are excluded. Search has no pagination or full-text index.

The GitHub client limits responses to 256 KiB and decoded text to 64 KiB. Directory and tree operations reject over 500 entries. Lists and matches stop emitting at 300 items or about 15,000 serialized characters. Reads return up to 20,000 characters, or 8,000 when a batch of long files would not fit. The agent can read a shortened file again. The executor caps serialized output at 45,000 characters for a file and 16,384 for other results. CPU, heap, SOQL and callout checks guard transaction budgets. Common secret patterns are filtered, but filtering cannot detect every secret.

Missing or concealed resources return NOT_FOUND_OR_HIDDEN. Authorization and throttling remain separate (UNAUTHORIZED, FORBIDDEN, RATE_LIMITED). Invalid paths, restricted files and unsupported data produce structured errors. Authentication failures during search abort the call. Partial trees fail with TRUNCATED_TREE, ENTRY_LIMIT or RESPONSE_TOO_LARGE and the truncation flag.

## Verify in Creative

1. Use an authorized active test agent with the three grants and a verified test project. Set readerKey and projectId in [repositoryExploration.apex](../scripts/apex/repositoryExploration.apex). The dedicated Step 6.2 verification reader was deactivated and its grants cleared after testing.
2. Run `sf apex run -o agentops-dev -f scripts/apex/repositoryExploration.apex`. The script selects a root text file, preferring README.md. For a repository with only directories at root, scope the list to a directory with text files.
3. Check USER_DEBUG for three successes, one commit SHA, a character count and a path match. The script checks revision consistency and prints no file content. Inspect truncated before interpreting results.
4. For an optional model-driven check, start a new workflow with a tool-enabled reader and a requirement linked to that project. Ask it to locate and explain a method without supplying file paths. Inspect the tool trace. Standalone Test Agent and Playground remain prompt-only.
