# Sprint 8 review and closeout

December 31, 2026 · myOrg (`agentops-dev`) · **Closed with open live checks**

Steps 8.1 to 8.4 are built, deployed and covered by passing automated tests. Two of the exit criteria were not shown live. They move to step 9.5 and are not counted as passed.

## Exit criteria

| Criterion                                                 | Result                                                                                                                            |
| --------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------- |
| A change to an existing component reaches Salesforce      | Met by RUN-000047, started and approved in the Build tab. Its page change arrived separately, through pull request 8 made by hand |
| A new component reaches Salesforce                        | **Open.** No run yet                                                                                                              |
| A staged test failure is repaired and reaches Salesforce  | **Open.** Repair is active in workflow v6 and has only run in automated tests. RUN-000047 is the latest run and predates v6       |
| Nobody edits the agent's branch by hand                   | Met by RUN-000047. Open for the two missing runs                                                                                  |
| An administrator builds and runs a new workflow on screen | **Open.** Not recorded                                                                                                            |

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

Each of these needs a person to approve and merge.

## Open for the owner

- Let only `main` use the `salesforce-dev` environment.
- Cancel RUN-000020, RUN-000029, RUN-000030 and RUN-000036. They are still waiting for approval.
- Decide whether this repository should stay public.
