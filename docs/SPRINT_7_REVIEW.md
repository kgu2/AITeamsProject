# Sprint 7 review and closeout

December 31, 2026 · myOrg (`agentops-dev`, 00D4x000004zpcrEAA) · Step 7.8 · **Ready to close, no blocking issue**

Steps 7.1 to 7.7 are implemented, deployed and covered by passing automated tests. RUN-000037 completed the whole path live, from the requirement to an approved commit and [draft pull request 2](https://github.com/kgu2/agentops-sandbox/pull/2). Some branches of the lifecycle, such as automatic correction after a failed validation, are proven only by automated tests. They are listed under [non-blocking limitations](#outstanding-issues).

| Label        | Meaning                                                                 |
| ------------ | ----------------------------------------------------------------------- |
| **Live**     | Observed in myOrg records, GitHub Actions or the sandbox repository     |
| **Fixture**  | Passing Apex, Jest or runner test with fixed model and GitHub responses |
| **Reviewed** | Confirmed by reading the source only                                    |

Details of each step are in [Sprint 7](sprint-7.md). Components and deployments are in [implementation status](IMPLEMENTATION_STATUS.md).

## Status by step

| Step                         | Completed functionality                                                  | Automated evidence                                                          | Live evidence                                                                                                 | Main limitation                                        |
| ---------------------------- | ------------------------------------------------------------------------ | --------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------ |
| 7.1 Isolated execution       | Fresh GitHub-hosted runner, pinned checkout, correlated result artifact  | AIWorkspaceInspectionTest, AIWorkspaceTest, AICiTest                        | Every live run since RUN-000029                                                                               | Artifact hosts must be trusted in Remote Site Settings |
| 7.2 File modification        | Applies a Developer change set, checks base, blob, path, tree and replay | AIWorkspaceApplyTest, runner tests                                          | Same runs                                                                                                     | Five files, 20,000 bytes each, text only               |
| 7.3 Commands and tests       | Fixed operation IDs in containers without network or credentials         | AIWorkspaceValidationTest, runner tests                                     | `syntax` and QA module cases only                                                                             | No Apex, org, browser or arbitrary command adapter     |
| 7.4 Self-correction          | Failed validation returns to the Developer, up to three times            | AIDebugCycleTest, AILifecycleTest                                           | None. Three attempts stopped before validation could fail                                                     | JavaScript modules only. Scope cannot change           |
| 7.5 Independent QA           | Separate plan and execution, bound to the verified patch                 | AIQualityGateTest, runner tests                                             | RUN-000036, RUN-000037                                                                                        | JavaScript module cases with JSON values               |
| 7.6 Feedback loops           | QA, review, Developer and human feedback, with limits and history        | AIFeedbackTest, AILifecycleTest                                             | RUN-000036, and RUN-000037 for design escalation with renewed approval. Human Request Changes is fixture only | Requirement loop not run live                          |
| 7.7 Approval and publication | Identity, readiness checks, exact publication, recovery, result File     | AIPublicationGateTest, AIGitPublicationTest, AIGitPullTest, AILifecycleTest | RUN-000037, [pull request 2](https://github.com/kgu2/agentops-sandbox/pull/2)                                 | Permanent publication failure needs a new run          |

## Workflow verification

The active workflow **Final approval and publication demo** (`RELEASE_DEMO77`, version 1, Max Steps 150) covers the whole lifecycle. It reuses the five existing agents. No agent, tool or earlier workflow was changed.

| #     | Lifecycle step                                    | Workflow step         | Evidence      |
| ----- | ------------------------------------------------- | --------------------- | ------------- |
| 1–3   | Requirement, analysis, design                     | `ba`, `design`        | Live, Fixture |
| 4     | Human approves the design                         | `designReview`        | Live, Fixture |
| 5     | Structured change set                             | `dev`                 | Live, Fixture |
| 6–8   | Workspace, application, validation                | `apply`               | Live, Fixture |
| 9     | Correction after failed validation                | `apply` → `dev`       | Fixture       |
| 10    | Independent QA                                    | `qa`, `quality`       | Live, Fixture |
| 11    | QA defect returns to the Developer                | `quality` → `dev`     | Live, Fixture |
| 12–13 | Review, blocking finding returns to the Developer | `review` → `dev`      | Live, Fixture |
| 14    | Dependent steps run again                         | all steps after `dev` | Live, Fixture |
| 15    | Human approves the exact implementation           | `approve`             | Live, Fixture |
| 16–18 | Preflight, feature branch, pull request           | `publish`, `pull`     | Live, Fixture |
| 19–20 | Result File, Completed                            | `done`                | Live, Fixture |

`AILifecycleTest` proves the handoffs in one deterministic run: failed QA, a revision that fails validation, a self-correction, a blocking review, a human Request Changes, then approval, publication and a pull request. It checks the exact order of 28 steps, five distinct patches, the approval history, and that only the fifth implementation was published.

## Integration and regression results

| Suite                                | Result                                                                                                                                                                                                       |
| ------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Apex regression on the deployed code | **301/301 across two runs.** `707aj00001eUOx0` hit the org file limit, which caused 100 failures in 13 classes. Those 13 classes then passed completely, 112/112, in `707aj00001eUpSc` without a code change |
| Previous full regression             | `707aj00001eTqC5`, 301/301, before the S7-07 wording change                                                                                                                                                  |
| Apex validation of all source        | `0Afaj00000wvp2oCAA`, 299/299, no coverage warnings. Run before the S7-06 and S7-07 corrections, which were validated separately (29/29 and 51/51)                                                           |
| Lightning Jest                       | 111/111 in 10 suites                                                                                                                                                                                         |
| ESLint                               | No findings                                                                                                                                                                                                  |
| Workflow runner                      | 51/51. The runner did not change after this result                                                                                                                                                           |
| Skipped tests                        | None                                                                                                                                                                                                         |

These tests use fixed model and GitHub responses. They do not prove live behavior.

| Scenario                               | Test                                                                                     |
| -------------------------------------- | ---------------------------------------------------------------------------------------- |
| Successful end-to-end execution        | AILifecycleTest, AIPublicationGateTest.publishesApprovedImplementation                   |
| Validation failure, then correction    | AILifecycleTest, AIDebugCycleTest.corrected, AIFeedbackTest.nestedCorrection             |
| QA and review failure, then revision   | AILifecycleTest, AIFeedbackTest.completeLoop                                             |
| Human Request Changes to the Developer | AILifecycleTest, AIFeedbackTest.humanChanges                                             |
| Design revision with renewed approval  | AIFeedbackTest.humanDesignChange, designEscalation                                       |
| Revision limit, budget, step limit     | AIFeedbackTest.limits, repeatedDefect, AIDebugCycleTest.guards                           |
| Infrastructure failure and recovery    | AICiTest.lostResponse, timedOut, AIDebugCycleTest.recovered, AIAsyncWorkflowTest         |
| Cancellation                           | AIFeedbackTest.recoveryAndCancellation, AIGitPublicationTest.cancelled                   |
| Duplicate dispatch prevention          | AICiTest.ambiguousPost, AIAsyncWorkflowTest.handoff                                      |
| Historical artifacts, stale evidence   | AIFeedbackTest.completeLoop, AIPublicationGateTest.staleOrForeignEvidence                |
| Approval integrity                     | AIPublicationGateTest.staleScreen, missingEvidence, replacedAfterApproval                |
| Repository drift                       | AIPublicationGateTest.drift, driftAfterBranch, AIGitPublicationTest.advanced             |
| Duplicate and concurrent publication   | AIGitPublicationTest.concurrentRequests, AIPublicationGateTest.unexpectedBranch          |
| Publication recovery                   | AIPublicationGateTest.recoversLostResponses, AIGitPublicationTest.reconcile              |
| Exact published content                | AIPublicationGateTest.differentTree, differentContent, qaFilesNeverPublished, exactFiles |
| Unauthorized approval or publication   | AIGitPublicationTest.unauthorizedUsers                                                   |
| Sprints 1–6                            | The remaining classes of the 36-class regression                                         |

## Live results

| Run                    | Result                                                                                                                                                                                                                                                                                                                                                                                                             |
| ---------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| RUN-000036             | QA failure, revision, QA pass, blocking review, second revision, repeated validation, QA and review. Stopped at final approval (Step 7.6 code)                                                                                                                                                                                                                                                                     |
| RUN-000037             | **Completed.** Design approved, version 1 validated on GitHub Actions, independent QA failed as intended. The Developer escalated to the Architect because of S7-07, and the revised design was approved again. Version 2 passed validation and QA, the review blocked it, and version 3 passed validation, five QA cases and review. Final approval, one commit and draft pull request 2 followed. 180,542 tokens |
| RUN-000038             | The Architect skipped the staged invalid version. Cancelled by hand. No later step ran                                                                                                                                                                                                                                                                                                                             |
| RUN-000039             | Stopped with `UNSAFE_CONTINUATION`. See S7-06                                                                                                                                                                                                                                                                                                                                                                      |
| RUN-000040, RUN-000041 | Stopped with `PROPOSAL_UNAVAILABLE`. Probably S7-07, not proven                                                                                                                                                                                                                                                                                                                                                    |

The two design approvals and the final approval in RUN-000037 were entered by Claude Code on the approver's instruction, and their comments say so. The approver saw the code, the results and the publication details before the final approval.

Checks after publication, made with Git and the public GitHub API:

- The branch has one commit, `8d72e1b`. Its parent is the approved base `99dcc61` and its only change is the new file `probe.js`.
- Its tree `c2b8cc4` equals the approved tree, and equals a tree built separately from the approved text.
- Main did not move. Pull request 2 is an open draft and is not merged. Its text contains no Salesforce link, credential or email address.
- Approving again was refused with _Approval already resolved_, publishing again with `PUBLICATION_CLOSED`, and a different identity with `REVIEW_REFRESH_REQUIRED`. GitHub did not change. An artifact replaced after approval was tested only with fixtures.

RUN-000038 to RUN-000041 used **Automatic correction check** (`CORRECTION_DEMO78`, version 1), which has no publication step. None of them produced a failed validation followed by a correction.

RUN-000038 to RUN-000041 changed nothing on GitHub.

## Defects and corrections in Step 7.8

| ID    | Finding                                                                                                                                                                                                                                                                           | Correction                                                                                                                                                                                                                                 |
| ----- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| S7-01 | No single test joined correction, QA, review, human changes and publication                                                                                                                                                                                                       | Added AILifecycleTest                                                                                                                                                                                                                      |
| S7-02 | The run header showed an internal step ID instead of the active step and agent                                                                                                                                                                                                    | The header shows the step label and agent key                                                                                                                                                                                              |
| S7-03 | Publication status and the pull request link were visible only after opening the right attempt                                                                                                                                                                                    | Added a Publication section to the run summary, including failures and the time of the last pull request check                                                                                                                             |
| S7-04 | The approval screen logged an error when evidence had no check list                                                                                                                                                                                                               | Missing lists are treated as empty                                                                                                                                                                                                         |
| S7-05 | Steps 7.4 and 7.5 still said that publication cannot be combined with corrections or QA                                                                                                                                                                                           | Documentation corrected                                                                                                                                                                                                                    |
| S7-06 | An agent could stop with `UNSAFE_CONTINUATION` for no reason. The secret scan also read the provider's encrypted reasoning, where random text can look like a key. A simulation gave about 1 to 5% false matches per model round, depending on length. Consistent with RUN-000039 | The scan skips only the encrypted field. All readable text is still checked. AIToolLoopTest.encryptedReasoning covers both cases                                                                                                           |
| S7-07 | The Developer could decline to propose a change (`PROPOSAL_UNAVAILABLE`). The first round said not to propose changes, and the next round did not lift that. In RUN-000037 the Developer gave this as its reason                                                                  | The first round now asks for a tool call only, and the next round says the change set is requested now. AIToolLoopTest.documentationOnly checks both messages. Confirmed in RUN-000037, where the Developer then proposed versions 2 and 3 |

No broken transition, wrong artifact selection or approval bypass was found.

## Security review

| Risk                                                   | Control                                                                                                                  | Evidence                                             |
| ------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------ | ---------------------------------------------------- |
| Unauthorized repository access                         | Project binds owner, name, numeric ID and branch. Agents cannot name another repository                                  | Fixture                                              |
| Path traversal, symlinks                               | Allowlisted path syntax and types in Apex and again in the runner. Links and special files are refused                   | Fixture, including traversal and link tests          |
| Untrusted repository instructions                      | Repository text, model output and logs are passed as untrusted data. They cannot select a step, waive a check or approve | Reviewed, Fixture                                    |
| Arbitrary commands                                     | Fixed operation IDs. QA supplies JSON values, never code                                                                 | Fixture                                              |
| Build scripts and dependencies                         | Containers have no network, capabilities or host environment. Install scripts are disabled and packages are hash checked | Reviewed. Container flags are not attacked by a test |
| Credential exposure                                    | The Named Credential stays in Salesforce. The runner job has `contents: read` and does not keep the checkout token       | Reviewed                                             |
| Workflow transitions                                   | Routes come from the saved workflow. Claims use a key and token                                                          | Fixture                                              |
| Approval bypass, stale evidence, artifact substitution | Identity fingerprint, File version and hash checks in every publication phase                                            | Fixture                                              |
| Duplicate or concurrent publication                    | One job per approval, reserved branch, no force update, no replay of an uncertain request                                | Fixture                                              |
| Salesforce deployment                                  | No deployment or metadata call exists in the Apex code or runner                                                         | Reviewed                                             |
| Excessive loops                                        | Limits on cycles, corrections, agent runs, external runs, tokens, steps and time                                         | Fixture                                              |

**What isolation does and does not guarantee.** Untrusted code runs in a container on a disposable GitHub runner. It receives a read-only copy of the files and no publication credential. The runner host itself has network access and a read-only GitHub token for the job. Isolation depends on GitHub's hosted runner and Docker. No penetration test was performed.

**Remaining security limits**

- The sandbox **main branch has no protection rule or ruleset** (checked December 31, 2026). AgentOps refuses to write to main, but GitHub itself does not enforce that, or a review before merge. The runner workflow also lives on main. AgentOps detects a changed workflow by its fingerprint and stops.
- One GitHub token covers reads, Actions dispatch, feature branches and pull requests. It is limited by repository and permission, not by operation. Another person who can write Apex in the org could use the same credential.
- Secret detection uses patterns and can miss a secret. The sandbox is public, so everything sent to it is public.
- A change set can edit test or lint configuration that is not on the restricted path list. The human approver must check for weakened tests.

## Outstanding issues

**Blocking sprint closure**

None.

**Non-blocking limitations**

- The Developer Edition org allows 2,500 new file versions in 24 hours. Apex tests count too, even though their records are rolled back. The 13 classes that save the most Files use about 380. When the limit is reached, a run cannot save its evidence and must not be started. Check `ContentPublicationLimit` with `sf org list limits -o myOrg` before a run or a full regression.

- Main branch protection in the sandbox is off. See the security limits.
- The pull request text is filtered for safety. It drops symbols such as `=` and `+`, shortens the design and can show _Withheld_ for a QA limitation, as in pull request 2.
- Automatic correction after a failed validation, human Request Changes, repository drift, publication recovery and the reviewer clarification pause are verified with fixtures, not live.
- Only `syntax` and QA module cases have run live. `install`, `build`, `unit`, `lint` and `analyze` are covered by runner tests with a substituted container.
- The Lightning screens were checked with Jest, not in a browser by the author of this review.
- A project has one testing policy, so a workflow with inspection steps cannot also wait for CI on its pull request.
- The approver must be the user who started the run.
- Model output varies. A model can ignore a staged defect, repeat a lookup or return an unavailable proposal. The run then stops safely and needs a new attempt.
- `PROPOSAL_UNAVAILABLE` does not show the Developer's own explanation.

**Future enhancements**

- Retry for a failed publication step without a new run.
- Separate GitHub credentials for reading, dispatch and publication.
- Apex, org and browser test adapters.
- Separate inspection and CI policies per project.

## Manual end-to-end test

**Setup**

1. In **AI Projects** open **AgentOps Development**. Expect `kgu2/agentops-sandbox`, branch `main`, Connected, and testing policy **AgentOps workspace inspection** with DISPATCH_WORKFLOW and correlation. Do not save the policy again unless the sandbox workflow changed.
2. In **Workflow Configuration** confirm that **Final approval and publication demo** version 1 is Published and active.
3. Record `git -C agentops-sandbox ls-remote origin`. Confirm that main has no `probe.js`.

**Run**

4. In **Requirements** choose **New requirement**. Select the project and workflow above. Use the three fields listed under [Step 7.6 manual verification](sprint-7.md#manual-verification-for-step-76). Choose **Submit & Run**. Expect about 180,000 to 300,000 tokens and up to nine GitHub Actions runs.
5. In **Run Monitoring** open the run. The header shows the current step with its agent, and Publication shows _Not published. Waits for final approval._
6. At **Approve solution design** check that the design lists only `probe.js` and keeps the three versions. Approve.
7. Expect in order: validation passes, QA fails with actual result 3, the Developer revises, QA passes, the review blocks on the missing comment, the Developer revises, and validation, QA and review pass. Replaced attempts carry a **Historical** badge.
8. At **Final approval** check: readiness is _Ready to approve_, implementation 3, one CREATE of `probe.js` with two lines, QA case passed, both feedback cycles in the revision history, and the untested checks under limitations.
9. To test Request Changes, choose it now, keep the Developer as target and add a comment. A new final approval opens later. The old one cannot be approved.
10. Approve. This publishes to the public sandbox. Expect Publication to change to _Pull request Draft_ with a link, and the run to finish as Completed.

**Check**

11. On GitHub compare the pull request with the approval: one commit, the approved base as parent, only `probe.js`, same content. Compare the commit tree with `expectedTree` in the publication result File.
12. Run `git -C agentops-sandbox ls-remote origin` again. Main is unchanged and one `agentops/…` branch is new. Do not merge.
13. **Rejection.** On another run choose **Reject** at final approval. Expect Rejected and nothing new on GitHub.
14. **Cancellation.** Cancel a run while an agent works. Expect Cancelled and no later step.
15. **Drift and replacement.** Follow steps 11 and 12 of the [Step 7.7 checks](sprint-7.md#manual-verification-for-step-77).
