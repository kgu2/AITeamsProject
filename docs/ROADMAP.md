# Roadmap

What to fix and improve next, from a review on January 2, 2027. **Sprint 10 is finished, except step 10.0, which only the owner can do.** Sprint 11 has not been started. What was done before is in the [history](HISTORY.md).

The review covered the documents, the core engine, the Build and approval screens, the GitHub workflows and the live org. It did not cover every class, and the screens were not used in Salesforce. RUN-000072, a small color change, is the measured example.

## Issues

Things that were wrong or risky at the time of the review. **I1 to I4 are solved.** I5 is open.

| ID  | Issue                                                                                                                                                                                                                          | Evidence                                              | Planned |
| --- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ----------------------------------------------------- | ------- |
| I1  | **One OpenAI server error ends the whole build.** Agents with tools retry only rate limits, and all five agents have tools. The [reference](REFERENCE.md#limits) promises retries after an outage                              | `AIToolLoop.model`, `AIToolLoopTest.providerFailures` | 10.2    |
| I2  | **Try again starts from zero.** Finished steps, approvals and tokens are lost                                                                                                                                                  | `AIRequirementService.launch`                         | 10.4    |
| I3  | **The size limit is reached too early.** Every byte is counted as a token, about 5 times too high. A small change already reached 92% of the limit in QA and review. Larger changes will probably fail, but this was not tried | RUN-000072, `AIContextBudget.estimate`                | 10.3    |
| I4  | **The instructions of the agents are not in git.** All five live agents differ from the setup script, and the script gives them no tools. A new install probably cannot complete a build, but this was not tried               | `seedCoreAgents.apex`                                 | 10.1    |
| I5  | **Anyone who can write to the sandbox can deploy.** `main` is not protected, and the environment `salesforce-dev` accepts any branch                                                                                           | GitHub, January 2, 2027                               | 10.0    |

## Enhancements

Things that work but could be better. **E1 to E3 are done.**

| ID  | Enhancement                                                                                                      | Reason                                                                                                                | Planned   |
| --- | ---------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------- | --------- |
| E1  | **Test the code before the final approval**                                                                      | The person approves code that has never run. Lint and tests start only after publishing                               | 10.5      |
| E2  | **Share files between agents**                                                                                   | RUN-000072 read 9 different files 34 times. 91% of its 180,665 tokens were input                                      | 10.3      |
| E3  | **Better notifications**                                                                                         | They cover only approvals and open Run Monitoring, not the Build tab. Nothing reports that a build finished or failed | 10.6      |
| E4  | **Check Apex before the merge**                                                                                  | Only the syntax is checked. Wrong types and failing tests appear after the merge                                      | Sprint 11 |
| E5  | **Survive changes to `main`**                                                                                    | Merging one build makes every other unpublished build start again                                                     | Sprint 11 |
| E6  | **Follow-up changes** on an open pull request                                                                    | Every correction after publishing needs a new build                                                                   | Sprint 11 |
| E7  | **Undo** a merged change from the Build tab                                                                      | Today this is done by hand on GitHub                                                                                  | Sprint 11 |
| E8  | Cost in dollars, a different model for each agent, a second reviewer, newer development tools (19 audit notices) | Useful, but nothing depends on them                                                                                   | Later     |

## Sprint 10: dependable builds

**Goal:** a build survives short outages, handles changes of 3 to 5 files, and shows the person code that has already been tested.

| Step | Work                                                                                                    | Solves | Size   | Done when                                                                                |
| ---- | ------------------------------------------------------------------------------------------------------- | ------ | ------ | ---------------------------------------------------------------------------------------- |
| 10.0 | **Owner:** protect `main`, limit the environment to `main`, decide whether the repositories stay public | I5     | Small  | GitHub shows both rules                                                                  |
| 10.1 | Put the live agents with their tools in git, and add a script that reports differences                  | I4     | Small  | The setup script creates the agents of today                                             |
| 10.2 | Retry OpenAI server errors, with a clear message if they continue                                       | I1     | Small  | A simulated outage does not end a build                                                  |
| 10.3 | Count tokens realistically, share files between agents, remove duplicate tools                          | I3, E2 | Medium | At least 30% fewer tokens for the same request, and a change of five files fits          |
| 10.4 | Continue a failed build from its last good step                                                         | I2     | Medium | Approved steps are not repeated                                                          |
| 10.5 | Run lint and component tests before the final approval. Begin with a short trial                        | E1     | Large  | The approval page shows real test results                                                |
| 10.6 | Notify on approval, finish and failure, and open the Build tab                                          | E3     | Small  | All three arrive and open the right build                                                |
| 10.7 | Add two larger and two Apex requests to the [benchmark](QUALITY.md#measure-again), then measure all 14  | –      | Medium | At least 8 of the original 10 succeed without help. The new four are reported separately |

### Results

| Step | Result                                                                                               |
| ---- | ---------------------------------------------------------------------------------------------------- |
| 10.0 | **Open:** the two settings [below](#step-100-for-the-owner). Both repositories stay public           |
| 10.1 | Done. `node scripts/agents.mjs check` reports no difference to the org. See [Setup](SETUP.md)        |
| 10.2 | Done. Automated tests simulate the outage. No real one happened                                      |
| 10.3 | Done. 36% fewer tokens, measured with the original ten requests. Two changes of five files succeeded |
| 10.4 | Done. RUN-000075 was stopped on purpose and continued at QA. Its approvals stayed                    |
| 10.5 | Done. The trial succeeded, so the tests are part of every build. They found two errors in 14 builds  |
| 10.6 | Done. All three messages arrived and opened the right build                                          |
| 10.7 | Done. 9 of the original 10 and 3 of the new 4 succeeded without help. See [Quality](QUALITY.md)      |

### Step 10.0 for the owner

Both are in the settings of `agentops-sandbox` on GitHub.

1. **Settings → Rules → Rulesets → New branch ruleset.** Target the default branch. Switch on **Require a pull request before merging** and **Require status checks to pass**, and choose the check **Component checks**.
2. **Settings → Environments → salesforce-dev → Deployment branches and tags.** Choose **Selected branches and tags** and add only `main`.

### Plan

**Order.** 10.1 comes first, so that every later change to an agent is tracked. 10.5 has the highest risk. If its trial fails, it moves to Sprint 11 and the rest is still finished.

**Cost.** Measuring all 14 requests uses roughly 1.5 to 2 million tokens. The monthly budget is 5 million.

**Decision in 10.5.** About 3,000 lines, 15% of the Apex without tests, supported the strict isolated checks of Sprint 7, which no active workflow used. The early tests now use the core of this code. The rest was removed after the sprint: automatic correction, the run of planned QA cases and the checks that could block an approval.

## Sprint 11: outline

Check Apex before the merge (E4), survive changes to `main` (E5), follow-up changes (E6) and undo (E7). To be planned now that the results of Sprint 10 are known.

What the measurement adds:

- **E4 is the most useful next step.** In RUN-000090 a wrong Apex test passed the early tests, because they do not run Apex. Only QA and the Code Reviewer noticed.
- **The Developer should know that a Lightning number field accepts only whole numbers** unless `step` is set. This caused the one failure of the original ten. It belongs in `AGENTS.md` of the sandbox. `discountCalculator`, which is already in the org, has the same error.
