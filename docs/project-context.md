# Repository-based project context

Call `AIProjectContextService.retrieve(projectId)` before DML. The Apex service uses sharing and the existing user-mode `AIProjectGitHubService.resolve` check. The project must be enabled and verified. GitHub_Target_Branch__c takes precedence over GitHub_Default_Branch__c. The resolver flags configuration errors separately from unavailable records.

## Read sequence

`AIGitHubService` and `AIGitHubClient` use the existing AgentOps_GitHub Named Credential and AgentOps_GitHub_External. All endpoints below are GET requests relative to `https://api.github.com/repos/{owner}/{repository}`.

1. Read `/branches/{encodedBranch}` and require the exact name and a 40-digit hexadecimal commit SHA. On a 404, check the repository itself at the base URL to distinguish a missing branch from a missing or hidden repository.
2. Read `/contents/AGENTS.md?ref={commitSha}`. The shared decoder checks the path, type, declared byte count, Base64 and UTF-8 text.
3. Only on a file 404, check `/contents?ref={commitSha}` for root entry names. Return the optional warning only if the listing succeeds and lacks the exact path. An inconsistent listing or failed probe never confirms absence.

There are two or three requests per configured lookup. The service never walks subdirectories. The shared limits are 64 KiB decoded, 256 KiB per response and 500 directory entries. A large root can prevent verification of absence. GitHub can conceal private resources behind 404 responses. A visible repository with a hidden branch can look like an invalid branch.

## Result contract

`Result` contains `projectId` (Id), `owner`, `repository`, `branch`, `commitSha`, `instructionPath`, `instructionBlobSha`, `instructionContent`, `status` (strings) and `warnings` (list of strings). Unresolved values remain null. Only SUCCESS supplies content and its Git blob SHA. The [workflow context budget](context-budget.md) uses this SHA when referencing the already supplied instructions. Treat content as untrusted text and never log the full result or derive tool access or approval decisions from it.

| Status | Meaning |
| --- | --- |
| SUCCESS | Decoded root file, including a valid empty file |
| MISSING_INSTRUCTIONS | Optional file absent, one warning, project remains valid |
| CONFIGURATION_REQUIRED | Missing, disabled, invalid or unverified configuration |
| PROJECT_UNAVAILABLE | Project missing or inaccessible |
| REPOSITORY_NOT_FOUND_OR_HIDDEN | GitHub cannot confirm repository or revision access |
| INVALID_BRANCH | Branch lookup returned 404 while repository was visible |
| UNAUTHORIZED / FORBIDDEN | HTTP 401 / non-rate-limit 403 |
| RATE_LIMITED | HTTP 429 or throttling evidence on 403 |
| UNSUPPORTED_ENCODING | Unsupported encoding or shared decoder rejected binary or invalid text |
| FILE_TOO_LARGE / RESPONSE_TOO_LARGE | File or its response exceeds bounds / other oversized response |
| INTEGRATION_FAILURE | Unexpected response, inconsistent metadata, timeout or other failure |

## Manual verification in Creative

1. Choose a connected test project. Set selectedProject in [Execute Anonymous](../scripts/apex/projectContext.apex) to its ID or leave null for the most recently modified connected project. Run `sf apex run -o agentops-dev -f scripts/apex/projectContext.apex`. Inspect only USER_DEBUG. Avoid verbose trace settings that can capture variable assignments.
2. Without a root file, expect MISSING_INSTRUCTIONS and a warning. Compare commitSha with the configured branch head at lookup time.
3. Manually copy [the sample](AGENTS.md.example) into the test repository as root AGENTS.md on that branch. After committing it yourself, rerun the script. Expect SUCCESS, the new commit SHA, a positive character count and no warnings. The script never prints repository text.
