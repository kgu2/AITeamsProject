# Setup

How to install AgentOps in a new org, connect GitHub and deploy automatically.

You need the Salesforce CLI, Node 22, an OpenAI API key, a Developer Edition org or sandbox, and a GitHub repository for the agents to work in. **Never use a production org.**

## 1. Install

```bash
npm ci
npm run lint
npm run test:unit
sf project deploy start --target-org my-org
sf org assign permset --target-org my-org --name AgentOps_Access --name AgentOps_Workflow_Manager
```

| Permission set                | For                                                                                |
| ----------------------------- | ---------------------------------------------------------------------------------- |
| **AgentOps Access**           | Everyone who uses AgentOps                                                         |
| **AgentOps Workflow Manager** | People who publish workflows and choose the tests of a project                     |
| **AgentOps Publisher**        | Uses a second GitHub key for writing. [Optional](SECURITY.md#separate-github-keys) |

## 2. Scripts

```bash
node scripts/agents.mjs create my-org
sf apex run --target-org my-org --file scripts/apex/setupRecovery.apex
sf apex run --target-org my-org --file scripts/apex/setupCleanup.apex
```

They are safe to run again.

- **agents.mjs create** creates the five agents from [config/agents.json](../config/agents.json). It never changes one that exists. See [all its commands](#work-on-agentops-itself).
- **setupRecovery** restarts lost work every hour.
- **setupCleanup** removes working Files of runs that ended more than 90 days ago, on the first of each month at 3:30. Files of every run with a publishing approval stay. Removed Files remain in the Recycle Bin for 15 days.

## 3. Keys

Keys belong only in Salesforce Named Credentials. Never put them in code, a requirement or a chat.

**OpenAI:** in Setup → **Named Credentials** → **External Credentials**, open the OpenAI credential and enter the key for its principal.

**GitHub:**

1. On GitHub create a [fine-grained token](https://github.com/settings/personal-access-tokens) for the sandbox repository only, with an expiry date.

   | Repository permission | Access                                                                                           |
   | --------------------- | ------------------------------------------------------------------------------------------------ |
   | Contents              | Read and write                                                                                   |
   | Pull requests         | Read and write                                                                                   |
   | Actions               | Read and write, to start the [tests before the approval](REFERENCE.md#tests-before-the-approval) |
   | Metadata              | Read-only, set automatically                                                                     |

   Do not grant Workflows.

2. In Setup → **External Credentials** → **AgentOps GitHub External**, edit the principal `GitHub_Principal`. Add the parameter `Token` with the raw value, without quotes and without `Bearer`.

Changing permissions of the same token needs no change in Salesforce.

## 4. Project

1. Open **AI Projects** from the App Launcher and create a project. Enter owner, repository and target branch, save, and choose **Test Connection**. It must show **Connected**.
2. Under **GitHub Actions testing** choose **Load workflows**, select the checks for pull requests (in the sandbox: **Component checks**) and choose **Save testing policy**.
3. Under **Setting to change** choose **Isolated workspace checks**, select **AgentOps workspace inspection**, allow dispatch and correlation, and save again. This allows the tests before the approval. GitHub serves their results from changing hosts, so Setup → **Remote Site Settings** must trust `https://productionresultssa0.blob.core.windows.net` to `productionresultssa39`.
4. Enter **Build Tab Workflow Key**. Without it the project is not offered in the Build tab.
5. Optional: set **Monthly Token Budget**. A warning appears at 80%, and work stops at 100%.

**If one of the two checks files changes on GitHub, choose Save testing policy again for it.** AgentOps remembers its fingerprint. Until then, a changed **Component checks** stops every run with `CI_WORKFLOW_CHANGED`, and a changed **AgentOps workspace inspection** means that the code is not tested before the approval. Do this, and any other change to the project's GitHub settings, while no run is active.

Put an `AGENTS.md` in the root of the repository with the rules the agents should follow. [Example](examples/AGENTS.md.example).

## 5. Workflow

1. In **Workflow Configuration** create a workflow with the key you entered in the project, 120 maximum steps and 3 retries.
2. Open **JSON**, paste [the full workflow](examples/full-sdlc.json) and choose **Apply JSON**.
3. Choose **Validate**, save and **Publish**.

In the last step of the workflow, `failedStep` names the GitHub steps whose failure starts an automatic correction. They must match the step names in the checks file exactly.

Now open the **Build** tab and try the request from the [demo](DEMO.md).

## 6. Deploy after a merge

The sandbox repository holds `salesforce-deploy.yml`. It starts when something under `force-app` is merged to `main`.

1. Lists the files changed since the last successful deployment.
2. Runs lint and component tests without access to the Salesforce key.
3. Signs in and confirms the org ID.
4. Compares each file with the org and stops if somebody changed it there.
5. Makes a dry run. If it succeeds, deploys the same files.

| Deployed                              | Never deployed                                      |
| ------------------------------------- | --------------------------------------------------- |
| Every changed file under `force-app`  | Profiles, permission sets and other access settings |
| Apex, only together with a test class | Deletions                                           |

To connect another org:

1. Create a private key and a certificate. In Salesforce create an External Client App for the JWT flow with that certificate and API access only.
2. Allow it only for users with one dedicated permission set, and assign that to the deployment user.
3. On GitHub create the environment `salesforce-dev` with the private key, client ID and username as secrets. Allow only the branch `main`.
4. Put the SHA-256 hash of the 18-character org ID in `EXPECTED_ORG` in the workflow file, then delete the local copy of the key.

To stop all deployments, disable the workflow on GitHub or remove the permission set from the deployment user.

**In the current org** the app is named **GitHub Deploy**, and its certificate expires on **December 31, 2027**. Deployments stop then until it is replaced. If a deployment fails, the next merge also delivers what was missing, so correct or revert the error first.

## Work on AgentOps itself

| Command                                | What it does                                                     |
| -------------------------------------- | ---------------------------------------------------------------- |
| `npm run lint`                         | Checks the Lightning code                                        |
| `npm run test:unit`                    | Runs the Lightning tests                                         |
| `npm run scan`                         | Scans for security and quality problems                          |
| `node scripts/related-tests.mjs --run` | Runs the Apex tests related to your changes, in `agentops-dev`   |
| `node scripts/agents.mjs check`        | Shows how the agents in the org differ from `config/agents.json` |
| `node scripts/agents.mjs pull`         | Copies the agents of the org into that file                      |
| `node scripts/agents.mjs update`       | Copies the file to the org. Not while a run is active            |

GitHub runs the first three on every push. Before a release, run all Apex tests, which takes about 4 minutes:

```bash
sf apex run test --target-org agentops-dev --test-level RunLocalTests --wait 20
```

- A full run saves about 450 Files. A Developer Edition org allows 2,500 a day, shared with the agents, so run only the related tests during the day.
- Do not deploy Apex while a run is active.
- Five failures in `TestPropertyController`, `DailyLeadProcessorTest` and `DataGenerationTest` come from other code in this org, not from this repository.
- `node --test scripts/verify-workspace.cjs` tests the isolated checks. It needs a clone of the sandbox in `agentops-sandbox/`, and tests the newest fetched version. After a reviewed change of that workflow, update the hash in the script.
