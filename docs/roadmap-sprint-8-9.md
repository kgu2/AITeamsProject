# Project evaluation and roadmap for Sprints 8 and 9

December 31, 2026 · **Finished. Sprint 8 is [closed](SPRINT_8_REVIEW.md), and Sprint 9 is [closed with accepted limits](SPRINT_9_REVIEW.md).** The owner chose this order on December 31, 2026. The scope baseline is the [master plan](../AgentOps%20%E2%80%94%20Master%20Implementation%20Plan.md).

## Summary

AgentOps can take a requirement through analysis, design, code, review and human approval to a GitHub pull request. The engine and its safety controls are well tested. The weak points are how often a run succeeds, the last step into Salesforce, and how hard the product is to follow.

The master plan makes Sprint 8 a visual workflow builder. Most of that sprint already exists in form-based screens. This roadmap therefore uses Sprint 8 for a simple app for end users and reliable delivery, and Sprint 9 to harden, measure and present the project.

## Evaluation

This section describes the state before Sprint 8 started. The first automatic deployment succeeded shortly afterwards.

### Measured on December 31, 2026

| Check                           | Result                                              |
| ------------------------------- | --------------------------------------------------- |
| Apex tests                      | 301/301 passed in one run, `707aj00001eZxGz`        |
| Apex coverage of AgentOps code  | 93.6% (11,722 of 12,529 lines), lowest class 76%    |
| Lightning tests                 | 111/111 passed                                      |
| ESLint                          | No findings                                         |
| Static scan, security and speed | 30 findings. One rated high for security, see below |
| Workflow runner tests           | Not run again. 51/51 in Sprint 7                    |
| Lightning screens in a browser  | Not checked in this evaluation                      |
| Daily file versions             | One full Apex test run used about 450 of 2,500      |

The security finding is a missing access check on the tool registry query. It reads tool settings from custom metadata, not business data, so the risk is low. One scanner engine (Flow) could not start, and the scanner had an internal error on one script. The scan is therefore not complete.

### All 38 recorded runs

| Outcome              | Runs |
| -------------------- | ---- |
| Completed            | 11   |
| Failed               | 16   |
| Cancelled            | 7    |
| Waiting for approval | 4    |

These include development and deliberate failure tests, so they are not a fair success rate. They do show a pattern: in **8 of the 16 failures the Developer agent did not return a usable change**. A prompt correction was made in Step 7.8. Both runs that finished after it succeeded, RUN-000037 and RUN-000043, which is too few to call it solved.

RUN-000043 used 118,253 tokens for one small component change. All runs together used about 1.26 million.

### Assessment by area

| Area                      | State           | Reason                                                                                                                            |
| ------------------------- | --------------- | --------------------------------------------------------------------------------------------------------------------------------- |
| Workflow engine           | Strong          | Versioned workflows, retries, limits, recovery and cancellation, all tested                                                       |
| Approvals and publication | Strong          | An approval is tied to the exact tested code. Verified live                                                                       |
| Automated tests           | Strong          | High coverage, but model and GitHub responses are simulated                                                                       |
| Agent reliability         | Weak            | See the failures above. No repeatable measurement exists                                                                          |
| Component quality checks  | Weak            | AgentOps waits for AgentOps CI, which does not test components. RUN-000043 was marked Completed while its component tests failed  |
| Automatic repair          | Partial         | Cannot change tests, even ones the Developer just wrote, and does not see the test error. Never proven live                       |
| Deployment to Salesforce  | Not working yet | Checks pass. The sign-in from GitHub fails. AgentOps does not show deployments                                                    |
| Workflow builder          | Mostly done     | Create, edit, clone, validate, publish and JSON exist. There is no diagram                                                        |
| Ease of use               | Weak            | Two testing modes that must be switched by hand, a run page with a lot of detail, and no picture of the process                   |
| Project upkeep            | Weak            | This repository has no automatic checks and no lock file, and its README is the Salesforce template                               |
| Acceptance                | Open            | Manual acceptance of Sprints 3, 4 and 5 was never completed. Only one user has access, so a second reviewer has never been tested |

## Preparation

| Task                                                                                                                                                                 | State                                        |
| -------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------- |
| First automatic deployment                                                                                                                                           | Done. `helloRecord` in the org equals `main` |
| Delete the local key folder                                                                                                                                          | Done                                         |
| Let only `main` use the `salesforce-dev` environment                                                                                                                 | Open, owner                                  |
| Remaining checks in the [auto-deploy plan](auto-deploy-plan.md#tests-before-relying-on-it)                                                                           | Done. All passed                             |
| Replace `gpt-4.1-mini` in AI Playground. [OpenAI retires it on January 14, 2027](https://developers.openai.com/api/docs/deprecations). The five agents do not use it | Done. Playground offers only `gpt-6-luna`    |
| Decide whether this repository should be public. The master plan describes a private one                                                                             | Open, owner                                  |
| Close RUN-000020, 29, 30 and 36, which are old and still waiting                                                                                                     | Done. Three cancelled, RUN-000036 rejected   |

## Sprint 8 — Simple app and reliable delivery

**Goal:** a person types what they want, approves it on the same page, and sees it arrive in Salesforce. They never open a configuration screen.

| Step                    | What gets built                                                                                                                                                                                                                                       | Done when                                                        |
| ----------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------- |
| 8.1 Correct checks      | AgentOps waits for **Component checks** on pull requests. A project keeps separate settings for pull requests and isolated checks, so nobody switches modes by hand                                                                                   | A run with failing component tests cannot be marked Completed    |
| 8.2 Simple app          | A **Build** tab, first in the AgentOps app: a prompt, plain progress steps, approvals on the page, and results. Project and workflow come from a default that an administrator sets once. The other tabs stay unchanged                               | A user goes from prompt to pull request without leaving the page |
| 8.3 Repair and recovery | The Developer sees a short, filtered test error and may correct tests it created in the same run. Existing tests stay protected, and each repair needs a new Final Approval. One automatic second attempt when the Developer returns no usable change | The failure from pull request 5, staged again, is repaired live  |
| 8.4 Deployment status   | The simple app shows Merged, Deploying, Deployed or Failed, with a link. AgentOps still never merges or deploys                                                                                                                                       | A live merge shows the correct result, including a failed one    |
| 8.5 Closure             | Regression, documents and the live runs below                                                                                                                                                                                                         | The exit criteria are met                                        |

### 8.2 Simple app in detail

- **A tab, not a separate app.** The org has reached its limit for custom apps.
- **Set up once.** An administrator enters the workflow key in **Build Tab Workflow Key** on the AI Project. A blank field hides the project from the tab.
- **One text box.** Acceptance criteria are optional.
- **Plain steps:** Understand, Design, Build, Check, Review, Publish, Test. They are derived from the saved workflow, not fixed in code.
- **Approvals on the page** with Approve, Ask for changes and Reject. The full document is one click away.
- **Final approval always shows the code changes.** It can be simplified, but what is being approved is never hidden.
- **Results:** what was built, whether the checks passed, and the pull request link. A stopped run says why and what to do next.
- **Your own builds only.** Approvals on other people's runs stay in My Approvals.
- **Same rules underneath.** The app uses the existing services, so permissions, reviewer checks and approval identity do not change.

### Progress on December 31, 2026

| Step | State                                                                                                                                                        |
| ---- | ------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 8.1  | Done. RUN-000047 waited for **Component checks** and passed. Failing checks stopped or repaired four later runs                                              |
| 8.2  | Done. RUN-000047 went from prompt to pull request in the Build tab. Reviewer warnings now appear above the final approval. Playground uses `gpt-6-luna` only |
| 8.3  | Done. RUN-000058 and RUN-000059 repaired a failed check live                                                                                                 |
| 8.4  | Done. The tab shows **Deployed** and **Deployment failed** for real merges                                                                                   |
| 8.5  | Closed. The missing live runs were done in 9.5. See the [review](SPRINT_8_REVIEW.md)                                                                         |

**What RUN-000047 taught us.** QA and the Code Reviewer both advised against the change because a page file was broken, but the approval screen did not show that. The change was approved and the color stayed the same. Three things now prevent a repeat: broken XML goes back to the Developer, the warning is shown first, and changed pages are deployed too.

**Deployment status.** An administrator enters the deployment file name in **Deployment Workflow File** on the AI Project. AgentOps only reads the result of the run that the merge started. A later manual run is not counted.

**Exit criteria**

- Three live runs reach Salesforce, started and approved in the simple app: a new component, a change to an existing component, and one with a staged test failure that is repaired.
- Nobody edits the agent's branch by hand in those runs.
- An administrator builds and runs a new workflow on screen without an Apex change. This is the original exit criterion of Sprint 8.

**Left out:** a drag-and-drop workflow builder and a separate workflow map. The builder forms already work, and the simple app shows progress.

## Sprint 9 — Harden, measure and present

**Goal:** the project can be shown to someone else, with measured results and honest limits.

| Step                    | What gets built                                                                                                                                                                         | Done when                                                           |
| ----------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------- |
| 9.1 Project upkeep      | Automatic lint, Lightning tests and static scan for this repository, a lock file, and fixes for useful scan findings                                                                    | A failing check is visible on every push                            |
| 9.2 Quality measurement | About ten fixed requirements that can be run again. Record success, repairs, tokens and time                                                                                            | A baseline exists, and prompt or model changes are compared with it |
| 9.3 Cost and storage    | Monthly token budget per project with a warning, cleanup rules for old Files, and fewer Files created by tests                                                                          | A run stops at the budget. Cleanup never removes approval evidence  |
| 9.4 Security tests      | Hostile text in requirements and repository files, two people acting at once, a second user as reviewer, and separate GitHub credentials for reading and publishing                     | Each case is tested and remaining risks are written down            |
| 9.5 Acceptance and demo | Remaining manual checks for Sprints 3 to 5, the [live runs left from Sprint 8](SPRINT_8_REVIEW.md#carried-over-to-step-95), a real README, an architecture page and a short demo script | Another person can follow the demo from the documents               |
| 9.6 Apex delivery       | **Optional.** Agents write Apex with tests, and the deployment runs those tests                                                                                                         | One Apex class and its test reach the org through a merge           |

### Sprint 9 progress

| Step | State                                                                                                                |
| ---- | -------------------------------------------------------------------------------------------------------------------- |
| 9.1  | Done. The checks run and pass on GitHub                                                                              |
| 9.2  | Done. Baseline 7 of 10, and 9 of 10 with the two repeated runs. [Results](quality-measurement.md)                    |
| 9.3  | Done. Token budget, monthly cleanup and a script that runs only related tests                                        |
| 9.4  | Done. [Tests and remaining risks](security-tests.md). The second GitHub token is open for the owner                  |
| 9.5  | Done. The live checks from Sprint 8 passed. [README](../README.md), [demo script](DEMO.md)                           |
| 9.6  | Done. An Apex class and its test reached Salesforce through a merge. [How it went](SPRINT_9_REVIEW.md#apex-delivery) |

See the [Sprint 9 review](SPRINT_9_REVIEW.md) for the evidence, accepted limits and what is left for the owner.

**What 9.1 found.** A new checkout could not be installed, because two lint packages needed different versions. `npm run lint` also failed when the sandbox checkout was present. Both are fixed, and a lock file pins every package.

**Scan rule.** The checks fail on Critical and High findings. All 22 High findings in the code are resolved: 21 fixed and one accepted with a comment in the code. About 4,800 lower findings, mostly style, are not blocking. The Flow engine is off because there are no flows.

**Registry query.** It now states system mode openly. The data is configuration only, and every tool call still checks the agent's own grants.

**Accepted for now:** 19 `npm audit` notices, 12 of them high. They are in development tools only and nothing from them is deployed.

**Exit criteria**

- At least 8 of the 10 fixed requirements finish without manual repair. Confirmed after the baseline.
- No open Critical or High security finding.
- Sprints 3 to 9 are accepted, or their open items are listed as accepted limits.

**Left out until there is a need:** document search for agents (RAG), more model providers, an MCP adapter, and live screen updates through Platform Events. The master plan calls these optional, and none of them addresses a problem found here.

## Main risks

| Risk                                          | Response                                                                               |
| --------------------------------------------- | -------------------------------------------------------------------------------------- |
| Model results vary between runs               | Measure repeated runs in 9.2. Do not judge a change by one run                         |
| Letting the Developer change tests hides bugs | Only its own new tests, no removal, independent review and a new approval              |
| Test errors carry hostile or private text     | Shorten and filter them, and treat them as data, never as instructions                 |
| The daily file limit blocks runs and tests    | Check the limit first. Reduce Files created by tests in 9.3                            |
| An older approval is lost when `main` changes | Finish or cancel waiting runs before merging. AgentOps refuses outdated work by design |

## Decisions

1. **Sprint 8 focus.** Decided: the simple app and reliable delivery, instead of a drag-and-drop builder.
2. **Tests the agent wrote.** Decided: repairs are allowed under the [limits in 8.3](remediation.md#reported-errors-and-the-agents-own-tests-sprint-83).
3. **Apex delivery.** Decided: built as step 9.6, after 9.2 showed 9 of 10.
4. **Repository visibility.** Recommended: private until the documents are ready to show.
