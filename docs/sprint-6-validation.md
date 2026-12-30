# Sprint 6 integration validation

## Runtime and trust boundaries

1. Salesforce owns the project, agent grants, workflow, approvals, execution state and Files. The seven business objects remain unchanged. The tool catalog is custom metadata. The existing AgentOps_Access and separate workflow manager permissions retain their previous roles.
2. At launch the run binds the configured project and target. The first repository step resolves the commit and tree. Authorized file readers retrieve optional root AGENTS.md at that SHA. A missing file is a warning. Authentication and integration failures remain distinct. Agents without grants do not gain access through shared context.
3. The provider loop offers granted functions. list_files enumerates a bounded directory, read_file returns bounded text and search_code scans a limited set at the pinned commit. A miss in a partial search is inconclusive. The provider receives correlated results across checkpoints. Only final validated output becomes an artifact.
4. Context budgeting preserves mandatory instructions, the task and required artifacts. It reuses identical reads and compacts older supplemental evidence. Mandatory overflow fails the step. See [budget rules](context-budget.md). Repository content is untrusted. Authorization, path and secret checks run server-side. Pattern checks cannot guarantee discovery of every possible secret. Keep credentials in Named Credentials and out of tracked files.
5. Run Monitoring reads the baseline and bounded step traces. Compare source blob IDs, read/cache status and input/output ContentVersion IDs. A read proves retrieval, not continued inclusion after compaction. [Trace limits](context-traceability.md) apply. Checkpoints preserve the baseline across pauses. A correction can use the verified PR head while retaining the original target.
6. QA and Code Reviewer receive the proposed artifact separately from baseline source. Final approval binds the proposal version and digest. Publication checks the approved identity, repository, parent and tree before non-forced writes. Drift requires a new proposal and human review. GitHub checks and writes are separate requests. PR protections and CI remain necessary.

## Regression evidence

Creative Developer Edition run `707aj00001eKqlRAAS` passed 237 test methods in 28 classes. Matching the 255 successful result rows to local annotations identified 18 additional @TestSetup methods. Salesforce reported 92% test-run coverage and 47% org-wide coverage. Jest passed 99 tests in 10 suites using the API-version override for runner 60 and project 67.

**Acceptance remains open.** Steps 6.1 through 6.5 passed regression. Step 6.6 verified live repository metadata and workflow configuration only. No application implementation or tests exist on the three inspected branches. Shared QA and reviewer agents lack repository grants and the Architect and Developer use earlier GitHub tools. Use isolated test agents with the three exploration grants and a source-bearing branch. Verify CI executes the application suite. Do not release on the basis of mocked publication alone. No runtime changes or deployment were needed for the review.

| Scope | Executable checks |
| --- | --- |
| Optional instructions, missing project configuration, auth, rate, encoding, size and malformed responses | AIProjectContextServiceTest, AIGitHubServiceTest, AIProjectGitHubTest |
| Tool grants, invalid arguments, unavailable files, bounded search, large responses | AIToolTest |
| Multiple calls, provider failure, resource exhaustion, duplicate reads, compaction, cross-agent SHA, new run, interrupted requests | AIToolLoopTest |
| Recovery, retries, cancellation and structured output validation | AIAsyncWorkflowTest, AIOrchestrationTest, AIChangeSetTest |
| Approval rejection, revision, drift, immutable versions and non-forced publication | AIApprovalIntegrationTest, AIApprovalServiceTest, AIRevisionTest, AIGitPublicationTest |
| Pull requests, automated testing and corrective workflows | AIGitPullTest, AICiTest, AICiMonitorTest, AIRemediationTest |
| Interactive regressions | Jest suites for Playground, Agent Builder and tester, workflows, project GitHub configuration, requirements, monitoring, approvals and inbox |

These checks use fixtures and mocks across multiple suites. They do not establish that a live model produced a correct implementation or that a real PR passed CI.

## Live verification procedure

1. Use a dedicated project and disposable target branch containing instructions, an existing implementation, dependencies and tests. Verify the CI workflow actually runs those tests. Record the target SHA. Confirm the five agents have the required read-only grants and the final gate names the Developer as proposal source.
2. Submit a behavior change without supplying paths. For example, ask a shipping calculator to waive shipping at the threshold while preserving charges below it. Require boundary tests and reuse of existing helpers. Compare the BA trace with GitHub. Review the requirements in My Approvals, then review the Architect design at its own gate.
3. Compare the baseline before and after each approval. Inspect the Developer trace for discovery and reads of existing source and related tests. Review the proposed diff for convention adherence, duplicate implementations and unrelated edits. Compare both reviewers' input versions with the Developer output and inspect their baseline reads. Require revision if evidence is incomplete.
4. Record the final version ID and digest. Exercise rejection or revision on a separate run. Confirm stale versions cannot publish. For drift, advance only a dedicated test target through an authorized independent change after proposal creation. Verify publication blocks with BASE_ADVANCED_REFRESH_PROPOSAL and a fresh run pins the new head. Never move a shared target for this test.
5. On a stable target have the assigned human review the exact replacement proposal. Approval may trigger publication immediately. Compare the PR base, changed paths and contents to the approved version. Check CI against the PR head, verify test counts and inspect any remediation and renewed approvals. Record terminal run status and PR link. Leave the PR unmerged.
6. After terminal status archive any isolated test workflow and deactivate its isolated agents. Preserve the run and artifacts. Do not pause jobs or delete test data as part of verification.
