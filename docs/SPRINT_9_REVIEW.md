# Sprint 9 review and closeout

December 31, 2026 · myOrg (`agentops-dev`) · **Closed with accepted limits**

AgentOps can be shown to somebody else. A request goes from the **Build** tab to Salesforce, a failed check is repaired without help, and the results and risks are written down with numbers.

The owner delegated all approvals, merges and deployments of this sprint to Claude. No second person has reviewed the result.

## Exit criteria

| Criterion                                                            | Result                                                                                                                                     |
| -------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| At least 8 of 10 fixed requirements finish without manual repair     | **Met as a combined figure, 9 of 10.** 7 in the baseline, 2 more after one correction. The ten were not all repeated                       |
| No open Critical or High security finding                            | Met. The scan reports none. [Five Medium risks](security-tests.md#remaining-risks) remain, and most need a setting that only the owner has |
| Sprints 3 to 9 are accepted, or their open items are accepted limits | Met. See [accepted limits](#accepted-limits)                                                                                               |

## Result by step

| Step                    | Result                                                                                                                                                                                                                           |
| ----------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 9.1 Project upkeep      | Lint, Lightning tests, an XML check and a static scan run on every push. They pass on GitHub                                                                                                                                     |
| 9.2 Quality measurement | Ten fixed requirements, a baseline and one comparison. See [quality measurement](quality-measurement.md)                                                                                                                         |
| 9.3 Cost and storage    | Monthly token budget per project with a warning and a stop. A monthly job removes old working Files and keeps those of every run with a publishing approval. `scripts/related-tests.mjs` runs only the tests that a change needs |
| 9.4 Security tests      | 19 cases in automated tests, stricter rules for the files an agent may change, and one live check with hostile text. See [security tests](security-tests.md)                                                                     |
| 9.5 Acceptance and demo | [README](../README.md), [architecture](ARCHITECTURE.md), [demo script](DEMO.md) and the live checks below                                                                                                                        |
| 9.6 Apex delivery       | Agents wrote the class `WorkingDays` and its test, and both reached Salesforce through a merge that ran the tests. It took four runs, see [below](#apex-delivery)                                                                |

## Live checks left from Sprint 8

| Check                                      | Evidence                                                                                                                                                         |
| ------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| A new component reaches Salesforce         | RUN-000053, pull request 10, `confirmButton`                                                                                                                     |
| A change to a component reaches Salesforce | RUN-000056, pull request 18, `helloRecord`. Later reverted as test 7                                                                                             |
| A failed check is repaired and deployed    | RUN-000059, pull request 20, `discountCalculator`. The agent's own test was wrong and failed on GitHub. The repair corrected it, and a new approval published it |
| The Build tab shows a failed deployment    | RUN-000051, pull request 14. The page shows **Deployment failed**, the reason and a link                                                                         |
| A run stops at the monthly budget          | RUN-000065 ended with `MONTHLY_BUDGET` after the budget was lowered while it worked. The Build tab explained it and disabled **Build it**                        |
| A new workflow built and run on screen     | **Requirements review only**, two versions, RUN-000061                                                                                                           |
| Deployment tests 2 to 7                    | All passed. See the [auto-deploy plan](auto-deploy-plan.md#tests-before-relying-on-it)                                                                           |

Nobody edited an agent's branch by hand.

## Apex delivery

| Run        | What happened                                                                                                                                                                                             |
| ---------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| RUN-000062 | Stopped, because the Code Reviewer read a file twice. Corrected in AgentOps                                                                                                                               |
| RUN-000064 | QA and the Code Reviewer found a wrong calculation, and it was corrected before the approval. After the merge the dry run refused the class, because Apex has no `%` operator. Salesforce was not changed |
| RUN-000066 | **Start a fix** corrected the operator. AgentOps stopped at the checks, because the checks file had changed in the meantime. The checks were green on GitHub, so pull request 22 was merged by hand       |
| RUN-000067 | Completed from the request to the merge. Its deployment delivered both classes and ran the four tests                                                                                                     |

As a last check, a commit put the wrong calculation back. Two of the class's own tests failed, the deployment stopped, and Salesforce kept the correct version. The commit was undone.

**Apex works, but it is less reliable than components.** Agents cannot compile Apex, so read it with more care. Ten Apex requirements like those in the [measurement](quality-measurement.md) would show how reliable it really is.

## Sprints 3 to 5

These sprints were waiting for manual checks. Later live runs cover most of them, although not with the exact scripts written at the time.

| Check                              | Evidence                                                                       |
| ---------------------------------- | ------------------------------------------------------------------------------ |
| Workflow editor and publishing     | Built and published on screen in a real browser                                |
| Submitting and following a run     | RUN-000060 and RUN-000061, submitted in **Requirements**                       |
| All approvals given, run completed | More than ten runs, for example RUN-000048 to RUN-000051                       |
| Changes requested                  | Requirements in RUN-000047, design in RUN-000024, final approval in RUN-000056 |
| Rejection                          | RUN-000036 and RUN-000063                                                      |
| Cancellation while waiting         | RUN-000020, RUN-000029 and RUN-000030                                          |
| Repair after a failed check        | RUN-000058 and RUN-000059, same branch and same pull request                   |
| A lost background job              | RUN-000058 and RUN-000063 stood still, and the recovery job continued them     |
| A run keeps its workflow version   | Automated test only                                                            |
| Another reviewer, revision limit   | Automated tests only                                                           |

## Defects found by using it

All are fixed and deployed.

| Found in              | Defect                                                                                                                                                                 |
| --------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| RUN-000052, 54        | The repair always stopped, because the analysis waited for tests that could not pass yet                                                                               |
| RUN-000058, 63        | Long runs stood still until the hourly recovery, because the chain of background jobs was too short                                                                    |
| RUN-000062            | One repeated read ended a run after 100,000 tokens. The agent now gets three reminders first                                                                           |
| Automated budget test | Changing the budget or the name of a project stopped its active runs                                                                                                   |
| RUN-000064            | The Developer used `%`, which Apex does not have. No agent noticed it, and pull requests had no check for Apex. They now check the syntax                              |
| Pull request 22       | After a failed deployment, the next merge sent only its own files. The files of the failed merge stayed missing. Each deployment now starts at the last successful one |
| Run Monitoring        | The page failed for runs with feedback loops                                                                                                                           |
| First cleanup         | The cleanup stopped with an error, because it read checksums as record IDs                                                                                             |

## Accepted limits

| Limit                                                                                                   | Why it is accepted                                                                                  |
| ------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------- |
| The full Apex regression was not run on the final code                                                  | The daily File limit was nearly used. Related tests passed. Run it before the next change           |
| No second person has signed in. Reviewer rules are proven by automated tests                            | One user works in this org                                                                          |
| Keyboard use, screen readers and two browsers at the same moment were not tested                        | Prototype for one person                                                                            |
| Apex types and tests are checked after the merge, by the dry run. A pull request checks only the syntax | A full check needs access to the org, and a public repository should not give that to unmerged code |
| The ten requirements cover Lightning components only                                                    | Apex is new in 9.6                                                                                  |
| Generated code can be wrong although every agent accepted it, as in RUN-000056                          | The person who approves must read the code                                                          |

## For the owner

1. **Protect `main`** in `agentops-sandbox` and require the component checks.
2. **Limit the `salesforce-dev` environment** to `main`.
3. **Decide whether both repositories stay public.**
4. **Create the second GitHub token** and assign **AgentOps Publisher**. See [the steps](security-tests.md#separate-github-credentials).
5. **Run the full Apex regression** when the daily File limit has recovered:

   ```bash
   sf apex run test --target-org agentops-dev --test-level RunLocalTests --wait 60
   ```
