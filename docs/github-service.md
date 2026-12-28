# GitHub REST reads (Step 5.2)

AIGitHubConnection keeps the original verification signatures and translates service errors to legacy outcomes. AIGitHubClient owns GET transport, segment and query encoding, headers, quota extraction, JSON parsing and safe diagnostics. AIGitHubService validates requests and projects GitHub results into typed Apex objects. No workflow, registry, record writes, redirects or retry loops are involved.

## Public static methods

Each returns `AIGitHubService.Result`. Check `error == null` before reading the indicated field. HTTP statusCode is null before a response. quota contains available remaining, used, reset (Unix seconds) and retryAfter (seconds) from the last response.

| Method | Success field |
| --- | --- |
| getAuthenticatedUser() | account.login |
| getRepository(String owner, String repo) | repository.full_name and default_branch |
| listBranches(String owner, String repo) | branches (first 100) |
| listBranches(String owner, String repo, Integer firstPage, Integer pageSize, Integer pages) | branches and nextPage |
| getBranch(String owner, String repo, String branch) | branch.name and branch.head.sha |
| listDirectoryContents(String owner, String repo, String path, String ref) | entries with name, path, type, sha and size |
| getFileContents(String owner, String repo, String path, String ref) | file.content (decoded UTF-8), path, sha and byte size |
| getRepositoryTree(String owner, String repo, String treeSha, Boolean recursive) | tree.sha, tree.truncated and tree.tree entries with mode |
| getRateLimit() | rate.remaining, used and reset for core REST |

Pass unescaped names. Use null ref for the repository default or supply a branch, tag or commit SHA. Root accepts null, empty string or /. Use relative paths without empty, dot or parent segments. A slash within a branch is encoded as part of one segment. Supply a tree SHA or ref to the tree endpoint. Only true sends recursive=1. No files or subtrees are fetched automatically.

## Bounds and errors

- One 10-second callout per request. Branch pages start at 1 (maximum starting page 1,000,000), size 1–100, up to three requests per invocation. A full last page yields a candidate nextPage that may be empty. Failed pagination discards partial results.
- Maximum 256 KiB per response before JSON decoding, 64 KiB per decoded file, 500 directory or tree entries and 300 branches. Large payloads may hit RESPONSE_TOO_LARGE before more specific checks. Directory listings are not paginated. ENTRY_LIMIT and TRUNCATED_TREE discard incomplete lists. Request smaller subtrees separately.
- Apex receives HTTP bodies before application checks. The platform can exhaust heap or cumulative timeout first. Budget checks reserve 2,000,000 bytes and 500 ms CPU before sending and check remaining callouts. These are estimates. Split large tasks across transactions and avoid retaining multiple payloads.
- INVALID_INPUT and LIMIT_REACHED occur before sending. TIMEOUT and CALLOUT_FAILED cover transport failures. BAD_REQUEST, UNAUTHORIZED, FORBIDDEN, NOT_FOUND_OR_HIDDEN, RATE_LIMITED, SERVER_ERROR and HTTP_ERROR classify HTTP failures. A 403 with zero remaining, Retry-After or a rate limit message indicates throttling. Future callers must schedule retries. Only allowlisted GitHub messages are returned verbatim.
- INVALID_RESPONSE covers malformed JSON and missing required fields. FILE_TOO_LARGE, UNSUPPORTED_ENCODING and BINARY_FILE reject unsupported data. UTF-8 and control-byte checks cannot identify all binary formats. Treat every field as untrusted data. Never run file contents, interpret them as instructions or log full results.

## Creative smoke test

Follow [credential setup](github-connectivity.md). The shared principal must have **Contents read-only** for branch, file and tree requests on private repositories in addition to metadata access. Confirm repository selection and organization approval. No token belongs in the script.

Copy [githubRead.apex](../scripts/apex/githubRead.apex) into Developer Console → Debug → Open Execute Anonymous Window. Replace YOUR_OWNER and YOUR_REPOSITORY in the two initial assignments only. Select Open Log, execute and filter for USER_DEBUG. Unedited placeholders run only user and quota checks. Expect HTTP 200, the intended account and repository, counts, README byte size and remaining quota. Use a nonempty repository with README.md at the default branch root. Missing README or a hidden repository can produce 404. Use normal logging levels and keep debug logs private.

See GitHub's [branches](https://docs.github.com/en/rest/branches/branches), [contents](https://docs.github.com/en/rest/repos/contents) and [trees](https://docs.github.com/en/rest/git/trees) documentation.
