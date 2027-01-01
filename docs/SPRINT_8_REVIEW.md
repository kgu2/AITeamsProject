# Sprint 8 review and closeout

December 31, 2026 · myOrg (`agentops-dev`) · **Closed. All exit criteria met**

Steps 8.1 to 8.4 are built, deployed and covered by passing automated tests. When the sprint was closed, three exit criteria had not been shown live. Step 9.5 showed them later the same day, and the table below includes them.

## Exit criteria

| Criterion                                                 | Result                                                                                                                                                    |
| --------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- |
| A change to an existing component reaches Salesforce      | Met by RUN-000047, started and approved in the Build tab. Its page change arrived separately, through pull request 8 made by hand                         |
| A new component reaches Salesforce                        | Met in 9.5 by RUN-000053 (`confirmButton`), pull request 10. The Build tab shows **Deployed**                                                             |
| A staged test failure is repaired and reaches Salesforce  | Met in 9.5 by RUN-000059 (`discountCalculator`), pull request 20. The failure was not staged: the agent's own test was wrong, and the repair corrected it |
| Nobody edits the agent's branch by hand                   | Met by all three runs                                                                                                                                     |
| An administrator builds and runs a new workflow on screen | Met in 9.5. **Requirements review only** was built, published, run and approved on screen in RUN-000061                                                   |

## What was checked at closure

| Check                 | Result                                                                                                                              |
| --------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| Source equals the org | All 289 class and component files match. Three differ in formatting only                                                            |
| Apex regression       | `707aj00001eb0lG`: 316 tests and 27 setup methods in 37 AgentOps classes, no failures. It started after the last class was deployed |
| Other classes in org  | Five failures in `DailyLeadProcessorTest`, `DataGenerationTest` and `TestPropertyController`. They are not part of this repository  |
| Lightning tests       | 148/148                                                                                                                             |
| Active workflow       | **Full SDLC** version 6, published with 73 maximum steps                                                                            |
| GitHub                | The merges of pull requests 5, 7 and 8 each have a successful deployment                                                            |

The earlier figure of 343 Apex tests counted the 27 setup methods.

## Carried over to step 9.5

1. Build a new component from the Build tab, merge it and confirm that the tab shows **Deployed**.
2. Stage a failing component test and confirm that the repair is proposed, approved and merged.
3. Confirm that a failed deployment shows **Failed** in the Build tab.
4. Build and run a new workflow on screen.
5. Run tests 2 to 7 of the [auto-deploy plan](auto-deploy-plan.md#tests-before-relying-on-it).

**All five are done.** See the [Sprint 9 review](SPRINT_9_REVIEW.md#live-checks-left-from-sprint-8).

## Open for the owner

- Let only `main` use the `salesforce-dev` environment.
- Decide whether this repository should stay public.
