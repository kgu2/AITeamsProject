# Step 6.4 context and token management

AgentOps budgets workflow requests automatically. No additional model settings, repository mappings, object fields or background jobs are required. The [workflow loop](repository-tool-calling.md) continues using the configured provider, verified project, agent grants and approved artifact pipeline.

## What counts

AIContextBudget measures the actual assembled prompt and instructions, including business data, acceptance criteria, prior deliverables, revisions, remediation inputs and root AGENTS.md. It measures the response schema, tool definitions, opaque provider continuations, call IDs and serialized results separately. This avoids building a second combined transcript for estimation.

The tool estimate charges UTF-8 bytes for serialized text and adds 1,024 units for the envelope, 64 per tool and turn, and 96 per result plus its ID. It accounts for escaping and multibyte text. This is a conservative planning estimate. It cannot predict exact provider tokenization.

Model__c stores a model name. The project has no model capability registry. The local ceiling remains 120,000 estimated units, with the configured agent output capped at 16,000. These ceilings are application policy and cannot guarantee compatibility with a smaller provider window. The code never raises the selected output limit. Tool rounds reserve the full capped output allowance, including Developer proposals, inside both the context ceiling and the remaining workflow allowance. Prompt-only agents retain the existing workflow estimate (ASCII pairs rounded up, additional UTF-8 bytes charged in full, plus 256 overhead) and also respect the conservative context ceiling. Their text output can be reduced to fit available space, with a 16-token minimum.

## What stays intact

The system and agent instructions, full authorized AGENTS.md, requirement, approval feedback, prior artifacts, exact change sets, schemas, call identifiers and provider continuation items are outside the compaction candidates. A missing instruction file remains optional. The existing GitHub size and sensitive-content rules still apply. An oversized mandatory request fails before dispatch. CONTEXT_BUDGET identifies a context fit failure. TOKEN_BUDGET identifies insufficient prompt-only workflow capacity. Existing PROMPT_SIZE, CHECKPOINT_LIMIT and TOOL_OUTPUT_LIMIT checks still apply.

Prior workflow outputs sharing the same Salesforce File version and proposal hash can refer to the first included copy. Every distinct artifact retains its full content. The original ContentVersion, approval binding and proposal digest are unchanged. Publication still uses the approved version. Generated summaries never replace reviewed material.

## Reuse and compaction

1. Each active agent step retains only its own history. File identity combines project ID, repository owner and name, commit SHA and case-sensitive path. A permitted read_file or github_read_file can refer to a successful retained read or the complete AGENTS.md reference. The new response keeps its own call ID. One reuse per identity is allowed. Each step then gets up to three reminders before the repeated-call safeguard stops a loop. Failures and unauthorized calls do not populate the cache.
2. When the reserved request would exceed its budget, reduce completed listings and search results first. A compacted entry carries a truncation marker, path when available, commit and up to three small sample entries. Earlier file results can then be replaced with explicit re-read references. The latest turn's files, sources referenced by its cache hits and any pending batch stay intact. Eviction removes the old fingerprint so the model can fetch the evidence again.
3. The same policy can reduce retained context above 90,000 tool characters or 210,000 conversation characters before the existing hard limits. The loop continues across Queueables using existing checkpoints and Salesforce Files. It checks CPU, heap, query and callout headroom. A provider response or platform allocation can still exceed available resources.

## Verification in Creative

Use Run Monitoring for normal workflows. Use mocked tests for pressure, retries and duplicates to avoid large live provider requests. In Developer Console, choose Test → New Run and select the methods below, or run the following from the DX project.

```powershell
sf apex run test -o agentops-dev --class-names AIToolLoopTest AIOrchestrationTest AIApprovalIntegrationTest AIGitPublicationTest AIRemediationTest --wait 20 --result-format human
```

| Scenario                         | Check                                                                                                                                                                                                                                                     |
| -------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Normal and multi-round execution | Use the [CI inspection requirement](repository-tool-calling.md#manual-verification-in-creative) on an authorized test project, or run explorationRounds. Confirm the same SHA, multiple correlated calls and one final output.                            |
| Duplicate prevention             | repeats and instructionReuseAndUsage verify a new call ID, an avoided GitHub request, one instruction copy and bounded repetition.                                                                                                                        |
| Budget pressure                  | compactReplay injects a synthetic 12,000-character listing. Inspect the retained IDs, opaque continuation, recent source and 2,000-token output reserve. protectMandatoryAndRecent checks older file eviction and unchanged schema.                       |
| Insufficient space               | requiredContext checks a mandatory request stops without a model call. largeContext checks an oversized Salesforce File remains unchanged.                                                                                                                |
| Usage and recovery               | Check the attempt timeline for estimated input, reported input and output, compactions and avoided reads. Compare step totals with the provider usage supplied by instructionReuseAndUsage and providerThrottle. interruptedRead checks the saved cursor. |
| Artifact integrity               | sharedVersion checks two references to one immutable file. Run approval, publication and remediation suites to verify review bindings, revision and approved publication through mocks. No live GitHub writes are needed.                                 |

The estimated total covers model responses with accepted usage data. The last estimate also describes a rejected budget check. Reported totals accumulate provider usage only, including across checkpoint handoffs. The existing retry and ownership checks prevent a stale worker from committing usage twice. A stateless provider receives the required reference once per request and may charge for it again each round. Earlier saved checkpoints can contain repository data under the existing Files retention rules.
