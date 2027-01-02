# User guide

For everyone who asks for changes, approves them or manages AgentOps. To install it, see [Setup](SETUP.md).

## Ask for a change

1. Open **App Launcher → AgentOps → Build**.
2. Describe the change in your own words. Under **Acceptance criteria** you can add what must be true at the end.
3. Choose **Build it**.

The page updates by itself. You can close it and come back later under **Your builds**. Salesforce notifies you when a build needs your approval, is finished or has stopped. The notification opens the build.

**What works well:** one small change, the name of the component, and one example of the result. Ask for a test. A new component needs a name that does not exist yet.

> Create a new Lightning component named orderTotal. The user enters a quantity and a unit price. It shows the total with two decimals, for example "Total: 30.00". Include a Jest test. Available on app pages. Change no other component.

A change can hold up to five files of 20,000 bytes each. Apex works too, but less reliably, because the agents cannot compile it. Ask for the class and its test class together.

## Approve

A build stops three times and waits for you.

| Approval     | What to look at                                                                              |
| ------------ | -------------------------------------------------------------------------------------------- |
| Requirements | Is this what you asked for?                                                                  |
| Design       | Are only the right files named?                                                              |
| Final        | The exact code, the result of the automatic tests, and the objections of QA and the reviewer |

- **Approve** continues. After the final approval AgentOps creates a branch and a draft pull request.
- **Ask for changes** sends your comment to the agent, which tries again.
- **Reject** ends the build.

**Automatic tests.** Before the final approval, lint and the component tests have already run on the code. If they found a problem, the Developer got up to two attempts to correct it. The page shows the result:

- **Passed:** with the number of tests.
- **Problems found:** with the messages. **Ask for changes** sends them back to the Developer.
- **Did not run:** with the reason. This does not stop you. They run again on the pull request.

Apex is not tested at this point, only after the merge.

**Read the code before the final approval.** In at least two of 24 measured builds, every agent and every test accepted code that did not work properly. Only a person noticed.

The final approval counts for exactly the files you saw. If anything changes afterwards, AgentOps refuses to publish.

## Finish

1. Open the pull request from the Build tab.
2. On GitHub choose **Ready for review**, then **Merge pull request**.
3. The Build tab changes from **Deploying** to **Deployed**.

AgentOps never merges. If a check fails, it analyzes the error, proposes a correction and asks you to approve again, at most twice.

To undo a deployment, revert the pull request on GitHub and merge the revert. A component that was new stays in Salesforce until you delete it in Setup.

## When something stops

The page says why and what to do. Administrators see the code in **Run Monitoring**.

| You see                                               | Code                                | Do this                                                                                                                     |
| ----------------------------------------------------- | ----------------------------------- | --------------------------------------------------------------------------------------------------------------------------- |
| The automatic checks found a problem                  | `CI_GATE_FAILED`                    | Do not merge. Open the pull request, then start again and mention the problem                                               |
| The automatic checks took too long                    | `CI_TIMEOUT`                        | See on GitHub whether they finished                                                                                         |
| The automatic checks could not be confirmed           | `CI_WORKFLOW_CHANGED`, other `CI_…` | The checks file changed. An administrator must choose **Save testing policy** again                                         |
| This project has used its token budget                | `MONTHLY_BUDGET`                    | Raise **Monthly Token Budget** on the AI Project, or wait until next month                                                  |
| This build reached its usage limit                    | `CONTEXT_BUDGET`, `TOKEN_BUDGET`    | Ask for a smaller change                                                                                                    |
| The Developer agent could not produce a usable change | `PROPOSAL_UNAVAILABLE`              | Ask for one small change and name the component                                                                             |
| The approved changes could not be published           | `BASE_ADVANCED_REFRESH_PROPOSAL`    | Somebody merged in the meantime. Start again                                                                                |
| OpenAI or GitHub was not available                    | `HTTP_503`, `HTTP_429`              | Wait a few minutes, then choose **Continue**                                                                                |
| A connected service did not confirm the last step     | `EXTERNAL_OUTCOME_UNKNOWN`          | Look for an open pull request on GitHub before you start again                                                              |
| A connected service refused access                    | `UNAUTHORIZED`, `FORBIDDEN`         | Check the keys, see [Setup](SETUP.md#3-keys)                                                                                |
| **Changed in Salesforce**, after the merge            | –                                   | Somebody edited the file in the org. Copy that change into the repository, or start the workflow by hand with **overwrite** |
| Nothing moves for an hour                             | –                                   | The hourly recovery restarts lost work. If it stays, check **Setup → Apex Jobs**                                            |

**Continue** does only the failed step again. Finished and approved steps stay. It is offered for seven days if the same step can succeed the next time.

**Start over** (or **Try again**) starts a new build with the same text. **Edit the request** lets you change it first.

## Watch the agents work

**Agent Office** shows a build as an animated office. Each agent sits at a desk, and a folder moves to whoever works next. Approvals have their own desk, and the GitHub server stands for the branch, the pull request and the tests.

- **Live:** while a build runs you see who works, for how long, and what was saved last. AgentOps saves the work of an agent in parts, so the details can arrive a little later.
- **Replay:** choose one of the last 20 builds. Play, pause, change the speed, or choose a step below the office to go there.

A replay uses the saved log of the build. Short actions are shown longer and waiting is shown shorter. The clock on the wall shows the real time.

## For administrators

| Tab                        | What it is for                                                           |
| -------------------------- | ------------------------------------------------------------------------ |
| **Metrics**                | Token use, limits and failures of all agents and builds                  |
| **Run Monitoring**         | Every step of a run: input, result, tokens, files the agent read, errors |
| **My Approvals**           | All approvals that wait for you, and earlier decisions                   |
| **Requirements**           | Start a run with a workflow of your choice                               |
| **Workflow Configuration** | Create, check and publish workflows                                      |
| **Agent Builder**          | Instructions, model and allowed tools of each agent                      |
| **AI Projects**            | Repository, tests, token budget. Open it from the App Launcher           |
| **AI Playground**          | Try a prompt without a workflow                                          |

### Watch usage and limits

**Metrics** refreshes every minute and has three parts.

- **Now:** what needs you, the token budget of each project, and the Salesforce limits that AgentOps uses. A limit is marked from 80%.
- **The last 7, 30 or 90 days:** tokens per day and agent, time and failures, how close each agent came to the [limits of one step](REFERENCE.md#limits), and the codes of failed steps.
- **Builds:** tokens, work time, wait for approvals and failures of each build. Choose a build to see the same for every step.

Good to know:

- It counts tokens, not money.
- Tests in **AI Playground** and **Agent Builder** use tokens but are not recorded, so the bill at OpenAI can be higher.
- You see the builds that you have access to. The monthly budget counts all of them.
- Deleted runs disappear from the numbers, also from the budget.

### Change a workflow

A published version never changes, and running builds keep the version they started with.

1. In **Workflow Configuration** open the workflow and choose **Create new version**.
2. Edit the steps, or paste JSON and choose **Apply JSON**. See [the format](REFERENCE.md#workflow-definition).
3. Choose **Validate**, save, then **Publish**. New runs use it from now on.

Publishing needs the permission set **AgentOps Workflow Manager**.

### Change an agent

Open it in **Agent Builder**, edit and save. This affects every new run. Then run `node scripts/agents.mjs pull` and commit the file, so the change is not lost. Afterwards measure again with the [fixed requirements](QUALITY.md#measure-again), because a small change in wording can have a large effect.

### Add a reviewer

Set the assignment of an approval step to a specific user. That person needs the permission set **AgentOps Access** and read access to the run, its requirement and its Files. Their approval is picked up within an hour by the recovery job. The approval that publishes must stay with the person who started the run.

### Cancel

**Cancel run** stops AgentOps when the current job ends, usually within half a minute. A model request or a GitHub job that is already running may still finish and cost money.
