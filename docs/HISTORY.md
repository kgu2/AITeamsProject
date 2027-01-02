# History

What each sprint delivered, what went wrong and what is still open. The plan itself is the [master plan](../AgentOps%20%E2%80%94%20Master%20Implementation%20Plan.md).

The detailed design notes, test scripts and reviews of every step were merged into the current documents on December 31, 2026. The originals are in git under the tag `docs-before-consolidation`, for example:

```bash
git show docs-before-consolidation:docs/SPRINT_7_REVIEW.md
```

## Sprints

| Sprint  | Delivered                                                                                                                         | State                                  |
| ------- | --------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------- |
| 1–2     | Connection to OpenAI, agents as records, Playground, Agent Builder, five core agents                                              | Closed                                 |
| 3       | Workflows as versioned data, background execution, retries, recovery, Requirements and Run Monitoring                             | Closed with accepted limits            |
| 4       | Approvals, revisions, workflow editor, My Approvals with notifications                                                            | Closed with accepted limits            |
| 5       | GitHub: reading tools, code proposals bound to an approval, publication, pull requests, waiting for checks, repair                | Closed with accepted limits            |
| 6       | Agents explore the repository themselves, `AGENTS.md`, token budgets, traceability                                                | Closed                                 |
| 7       | Isolated checks on GitHub, independent QA, feedback loops, approval of the exact implementation                                   | Closed                                 |
| 8       | **Build** tab, component checks, better repair, deployment status                                                                 | Closed                                 |
| 9       | Automatic project checks, quality measurement, monthly budget and cleanup, security tests, demo, Apex delivery                    | Closed with accepted limits            |
| After 9 | Faster runs and tests, shorter documentation                                                                                      | December 31, 2026                      |
| After 9 | **Metrics** tab, first called Operations: usage, limits and failures of the agents                                                | January 1, 2027                        |
| After 9 | **Agent Office** tab: an animated view of what each agent does, live or as a replay                                               | January 2, 2027                        |
| 10      | Dependable builds: tests before the approval, **Continue**, retries after outages, 36% fewer tokens, notifications, agents in git | Closed, except step 10.0 for the owner |

The owner delegated all approvals, merges and deployments of Sprints 9 and 10 to Claude. No second person has reviewed the result.

## What was shown live

The test data was removed from the org after Sprint 9, so runs before RUN-000072 can no longer be opened in Salesforce. The pull requests and commits are still on GitHub.

| What                                                 | Evidence                                                             |
| ---------------------------------------------------- | -------------------------------------------------------------------- |
| First run from request to green checks               | RUN-000026                                                           |
| Isolated checks with two feedback loops              | RUN-000036. Publication of that workflow: RUN-000037, pull request 2 |
| The whole way from the **Build** tab                 | RUN-000047                                                           |
| A new component reaches Salesforce                   | RUN-000053, pull request 10, `confirmButton`                         |
| A change reaches Salesforce                          | RUN-000056, pull request 18, `helloRecord`                           |
| A failed check is repaired and deployed              | RUN-000059, pull request 20, `discountCalculator`                    |
| The Build tab shows a failed deployment              | RUN-000051, pull request 14                                          |
| A run stops at the monthly budget                    | RUN-000065                                                           |
| A workflow is built and run on screen                | RUN-000061                                                           |
| Hostile text is ignored                              | RUN-000063                                                           |
| An Apex class with its test reaches Salesforce       | RUN-000064, 66 and 67, pull requests 21 to 23, `WorkingDays`         |
| Changes requested, rejected, cancelled               | RUN-000024, 47 and 56. RUN-000036 and 63. RUN-000020, 29 and 30      |
| A lost background job is continued                   | RUN-000058 and RUN-000063                                            |
| Early tests find an error, the Developer corrects it | RUN-000078 and RUN-000080                                            |
| Changes requested after the early tests              | RUN-000075, 82 and 90                                                |
| A stopped build continues at the failed step         | RUN-000075. Stopped on purpose with a low token budget               |
| Notifications arrive and open the right build        | RUN-000075 (approval), RUN-000085 (finished), RUN-000091 (stopped)   |

## Deployment tests

All passed on December 31, 2026. After each one the component was read back from the org.

| Test                                     | Result                                                         |
| ---------------------------------------- | -------------------------------------------------------------- |
| 1. Merge a changed text                  | In the org, with pull requests 5, 7, 8 and 18                  |
| 2. Close a pull request without merging  | The org did not change                                         |
| 3. Merge a component that cannot install | Dry run failed, the org did not change. `56df43b`              |
| 4. Merge only documentation              | No deployment started. `72e1c58`                               |
| 5. Merge a failing component test        | The job with the Salesforce key did not start. `a159fa5`       |
| 6. Wrong org ID                          | Stopped before the dry run. Pull request 14                    |
| 7. Revert                                | The earlier text returned. `e795242`                           |
| 8. Merge Apex that fails its own test    | The org did not change, the message names the tests. `b3935fd` |

## Defects found by using it

All are fixed and deployed.

| Found in        | Defect                                                                                                                       |
| --------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| RUN-000017      | Six file reads in one answer stopped a run. Up to ten are now accepted                                                       |
| RUN-000026      | Agents saw the old status of a request and discussed it. They now get only the business fields                               |
| RUN-000043      | A run was Completed although its component tests failed, because it waited for the wrong check                               |
| RUN-000052, 54  | The repair always stopped, because the analysis waited for tests that could not pass yet                                     |
| RUN-000058, 63  | Long runs stood still until the hourly recovery, because the chain of background jobs was too short                          |
| RUN-000062      | One repeated read ended a run after 100,000 tokens. The agent now gets three reminders                                       |
| RUN-000064      | The Developer used `%`, which Apex does not have. Pull requests now check the syntax of Apex                                 |
| RUN-000066      | The run stopped because the checks file had changed. This is intended, see [Setup](SETUP.md#4-project)                       |
| Pull request 7  | The component was deployed but not its page. The deployment now covers all of `force-app`                                    |
| Pull request 22 | After a failed deployment, the next merge sent only its own files. It now starts at the last successful one                  |
| Budget test     | Changing the budget or name of a project stopped its active runs                                                             |
| Run Monitoring  | The page failed for runs with feedback loops                                                                                 |
| First cleanup   | It stopped with an error, because it read checksums as record IDs                                                            |
| RUN-000073      | The test step stopped, because it saw the GitHub job before GitHub had given it its final name                               |
| RUN-000074      | The early tests could not start, because the packages for Lightning tests were larger than the limit                         |
| RUN-000075, 76  | The messages for finished and stopped builds were never sent. A trigger may not ask how long the chain of background jobs is |

## Accepted limits

| Limit                                                                                                      | Why it is accepted                                                                              |
| ---------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------- |
| No second person has signed in. Reviewer rules are proven by automated tests                               | One user works in this org                                                                      |
| Keyboard use, screen readers and two browsers at the same moment were not tested                           | Prototype for one person                                                                        |
| Apex types and tests are checked only after the merge, by the dry run                                      | A full check needs access to the org, which unmerged code in a public repository should not get |
| An OpenAI outage was only simulated, and **Continue** was tried only after a stop at the budget            | No real outage happened during Sprint 10                                                        |
| The strict [isolated checks](REFERENCE.md#isolated-checks) are kept, although no active workflow uses them | The early tests use their core. Whether to remove the rest is an open decision                  |
| Generated code can be wrong although every agent accepted it                                               | The person who approves must read the code                                                      |
| The cleanup was tried as a preview only                                                                    | No run is older than 90 days                                                                    |

## Open for the owner

Planned work is in the [roadmap](ROADMAP.md).

1. **Protect `main`** in `agentops-sandbox` and require the component checks.
2. **Limit the environment `salesforce-dev`** to `main`.
3. **Decide whether both repositories stay public.**
4. **Create the second GitHub token** and assign **AgentOps Publisher**. See [the steps](SECURITY.md#separate-github-keys).
5. **Replace the deployment certificate** before December 31, 2027.
