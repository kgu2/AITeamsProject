# Project evaluation and roadmap for Sprints 8 and 9

December 31, 2026 · **Proposal.** Nothing in Sprint 8 or 9 has started. The scope baseline is the [master plan](../AgentOps%20%E2%80%94%20Master%20Implementation%20Plan.md).

## Summary

AgentOps can take a requirement through analysis, design, code, review and human approval to a GitHub pull request. The engine and its safety controls are well tested. The weak points are how often a run succeeds, the last step into Salesforce, and how hard the product is to follow.

The master plan makes Sprint 8 a visual workflow builder. Most of that sprint already exists in form-based screens. This roadmap therefore uses Sprint 8 to make delivery reliable and visible, and Sprint 9 to harden, measure and present the project.

## Evaluation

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

## Before Sprint 8

1. Finish the first automatic deployment, then run the seven checks in the [auto-deploy plan](auto-deploy-plan.md#tests-before-relying-on-it).
2. Let only `main` use the `salesforce-dev` environment, and delete the local key folder.
3. Replace or remove `gpt-4.1-mini` in AI Playground. [OpenAI retires it on January 14, 2027](https://developers.openai.com/api/docs/deprecations). The five agents use `gpt-6-luna` and are not affected.
4. Decide whether this repository should be public. The master plan describes a private one.
5. Close RUN-000020, 29, 30 and 36. The last three can no longer publish because `main` has moved, and RUN-000020 is from an early workflow version.

## Sprint 8 — Reliable delivery you can follow

**Goal:** a requirement for a Lightning component reaches Salesforce without manual repair, and you can see where it is at every moment.

| Step                     | What gets built                                                                                                                                                                                      | Done when                                                                 |
| ------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------- |
| 8.1 Correct quality gate | A new version of the Full SDLC workflow that waits for **Component checks**. Separate settings for inspection and pull request checks, so nobody switches modes by hand                              | A run with failing component tests cannot be marked Completed             |
| 8.2 Repair that works    | The Developer sees a short, filtered test error and may correct tests it created in the same run. Existing tests stay protected, tests cannot be removed, and each repair needs a new Final Approval | The PR 5 failure, staged again, is repaired live                          |
| 8.3 Fewer dead ends      | One automatic second attempt when the Developer returns no usable change, its explanation on screen, and retry of a failed publication step without a new run                                        | Each case is tested, and a stopped run says what to do next               |
| 8.4 Deployment status    | The run page shows Merged, Deploying, Deployed or Failed, with a link. Read only. AgentOps still never merges or deploys                                                                             | A live merge shows the correct result, including a failed one             |
| 8.5 Workflow map         | A diagram of the workflow in the builder and on the run page, with the current step highlighted. Selecting a step opens the existing form                                                            | You can tell the current step and the next action without opening details |
| 8.6 Closure              | Regression, documents and the live runs below                                                                                                                                                        | The exit criteria are met                                                 |

Order: 8.1 comes first because 8.2 depends on it. 8.5 is independent and can move.

**Exit criteria**

- Three live runs reach Salesforce: a new component, a change to an existing component, and one with a staged test failure that is repaired automatically.
- Nobody edits the agent's branch by hand in those runs.
- An administrator builds and runs a new workflow on screen without an Apex change. This is the original exit criterion of Sprint 8.

**Left out:** drag-and-drop editing on the diagram. It is the most expensive part of the original sprint, and the forms already do the job.

## Sprint 9 — Harden, measure and present

**Goal:** the project can be shown to someone else, with measured results and honest limits.

| Step                    | What gets built                                                                                                                                                     | Done when                                                           |
| ----------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------- |
| 9.1 Project upkeep      | Automatic lint, Lightning tests and static scan for this repository, a lock file, and fixes for useful scan findings                                                | A failing check is visible on every push                            |
| 9.2 Quality measurement | About ten fixed requirements that can be run again. Record success, repairs, tokens and time                                                                        | A baseline exists, and prompt or model changes are compared with it |
| 9.3 Cost and storage    | Monthly token budget per project with a warning, cleanup rules for old Files, and fewer Files created by tests                                                      | A run stops at the budget. Cleanup never removes approval evidence  |
| 9.4 Security tests      | Hostile text in requirements and repository files, two people acting at once, a second user as reviewer, and separate GitHub credentials for reading and publishing | Each case is tested and remaining risks are written down            |
| 9.5 Acceptance and demo | Remaining manual checks for Sprints 3 to 5, a real README, an architecture page and a short demo script                                                             | Another person can follow the demo from the documents               |
| 9.6 Apex delivery       | **Optional.** Agents write Apex with tests, and the deployment runs those tests                                                                                     | One Apex class and its test reach the org through a merge           |

**Exit criteria**

- At least 8 of the 10 fixed requirements finish without manual repair. Confirm this target after the first baseline.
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

## Decisions needed

1. **Sprint 8 focus.** Recommended: reliable delivery plus the map, instead of a drag-and-drop builder.
2. **Tests the agent wrote.** Recommended: allow repairs under the limits in 8.2.
3. **Apex delivery.** Recommended: decide after 9.2 shows that component delivery is reliable.
4. **Repository visibility.** Recommended: private until the documents are ready to show.
