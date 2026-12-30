# Step 6.5 context versioning and traceability

## Run baseline

At launch, a repository-aware workflow binds the verified project's ID, repository owner, repository name, effective target branch and configuration revision. The first tool-enabled step resolves the commit and root tree. AI_Run__c.Context_JSON__c holds that snapshot, including the pin timestamp and status. Large contexts use the existing Salesforce Files mechanism. Opening Run Monitoring reads saved state without querying live GitHub. No repository configuration is required for prompt-only workflows.

The first authorized instruction lookup records the root AGENTS.md status and Git blob SHA when available. Each subsequent file-authorized agent reads that exact commit and checks the recorded status and identity. This keeps the text scoped to an authorized conversation. Missing instructions are optional. NO_FILE_GRANT indicates that a step lacked file-read access. A later authorized step can establish the instruction identity. An inconsistent result stops execution. No extra instruction text is saved for audit.

Queueable handoffs, retries, recovery and approval pauses use the saved snapshot. A new run resolves its own target. Remediation preserves the original target in the existing correction state. It uses a separate working snapshot for the previously verified PR head, with its own instruction identity. The run panel continues to identify the original baseline. The attempt identifies the effective commit. Proposed changes are supplied as separate artifacts, never substituted into GitHub reads.

## Attempt manifest

AI_Step_Run__c.Tool_Trace__c stores the bounded JSON manifest for repository-aware agent steps. Existing permission checks, user-mode queries, execution ownership and step history protections still apply. Inspect a run and select an attempt in Run Monitoring. Input and output are collapsed by default. File access continues through Salesforce Files.

| Field | Meaning |
| --- | --- |
| runId, stepId, baseline | Run and attempt IDs and original repository, branch, commit, initializedAt, status and AGENTS.md identity |
| commitSha, instructions, instructionBlobSha | Actual tool snapshot and instruction retrieval for this attempt. A prompt-only step has no tool commit. |
| activity | One entry per provider call ID. Includes tool, model round, safe path or query, status, duration in milliseconds, blob SHA when available, cache reference, truncation and compaction flags. |
| events | Ordered model, tool, retry, compaction and failure events. The final status per ID replaces earlier attempts in activity. |
| inputs, generated | Node and step identifiers, immutable ContentVersion ID when file-backed, revision and digest when available. An inline result is identified by its step. |
| correction | Prior approved proposal, failed CI report, analysis version, parent and approval references for a correction |
| rounds, calls, retries, tokens | Model attempts, completed logical calls, retries and provider-reported total tokens. Estimated input, actual input and output, output reservation, compactions and avoided reads remain separate. |

The manifest is rebuilt from the current checkpoint. Replaying a saved checkpoint does not append an additional history file. The successful-read section counts direct file retrievals only. Cache hits refer to earlier evidence, and search scans or directory entries do not establish a direct file read. A successful read may have returned a preview or been compacted later. It does not prove the model retained or relied on the content. The trace identifies available prior artifacts without inferring which ones influenced the answer.

Sensitive paths and free-form searches are masked. Only short code identifiers passing the search filter can appear. Tool errors use application codes. Trace entries exclude source bodies, raw provider payloads and prompt text. Existing checkpoints can still contain working data. The manifest keeps up to 32 ordinary input references plus a revision source. Above 32,768 characters it marks limited, reduces the event log and, if necessary, omits the activity and input lists. Historical runs may lack these new fields.

## Approval and drift

QA and Code Reviewer receive the exact proposed artifact via prior outputs, alongside applicable design and correction evidence. The proposal version map distinguishes proposed content from committed source. The approval binds the producing step, latest file version, digest and repository snapshot. Revision requires renewed review. A superseded or replaced version cannot be published under an earlier approval.

Publication validates the approved snapshot against the workflow and checks the live repository ID, target commit and tree before branch creation, build and ref publication. The feature branch starts at the approved parent. The update requires the expected feature head and uses force=false. A target mismatch returns BASE_ADVANCED_REFRESH_PROPOSAL. Inspect any existing feature branch, start a new run on the current target and obtain fresh review. There is no automatic rebase or merge. GitHub checks and writes are separate API calls, so target drift can still occur between them. Existing PR and CI checks remain applicable.

## Manual verification in Creative

1. Use a dedicated non-sensitive test repository or branch approved for provider disclosure. Set the target and verify the connection. Include root AGENTS.md and a small source file. Record the initial head and blob IDs.
2. Use a workflow with two file-authorized agents and a human approval. Ask one agent to explain the implementation and the second to verify the explanation from source. Supply no paths. Select each attempt and compare its commit with the run panel and recorded head.
3. Expand **Exploration history and token usage**, **Successful file reads** and **Artifact references**. Check paths and blob IDs against GitHub at that commit. Compare the second agent's available inputs with the first output. Use mocked tests for deterministic failed, cached, truncated and compacted calls.
4. At the approval pause refresh the run. Compare the baseline, timestamp, instruction blob and proposed version before and after the pause. Requesting a revision must leave the old assessment in history and produce a distinct version for fresh review.
5. For drift use the mocked **AIGitPublicationTest.advanced** scenario before any real publication. It moves the simulated target after approval and checks that the original version and digest remain unchanged. For a manual rehearsal, have an authorized maintainer advance only the dedicated test target during the pause. The existing run must retain its initial SHA. Never approve solely to trigger a test write.
6. Start a separate run on the updated target and compare its baseline with the old run. Use the mocked suites below to verify branch creation, replacement rejection, PR creation, testing and remediation without remote writes. Real publication still requires its normal human approval.

```powershell
sf apex run test -o agentops-dev --class-names AIToolLoopTest AIRunMonitoringTest AIApprovalIntegrationTest AIGitPublicationTest AIGitPullTest AICiTest AIRemediationTest --wait 25 --result-format human
```
