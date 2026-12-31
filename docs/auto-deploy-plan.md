# Auto-deploy plan

December 31, 2026 · **Plan agreed in outline. Nothing here is built.** Work starts after RUN-000042 is finished.

## Goal

After you merge a pull request into `main` of `kgu2/agentops-sandbox`, GitHub Actions deploys the changed Lightning components to myOrg. You still approve the code and merge it. The merge is the approval to deploy, and there is no second prompt.

```text
AgentOps opens a draft pull request   (exists today)
  → component checks run on GitHub    (new)
  → you review and merge              (stays manual)
  → dry run, then deploy to myOrg     (new, starts by itself)
```

This replaces the current project rule against automatic deployment. It covers the Developer Edition org only, never production.

## Scope of the first version

| Included                                                                | Not included                                   |
| ----------------------------------------------------------------------- | ---------------------------------------------- |
| Components under `force-app/main/default/lwc` that changed in the merge | Apex, objects, permissions and Lightning pages |
| New and updated components                                              | Deleting components from the org               |
| A manual **Run workflow** button to redeploy                            | Automatic merging                              |
| Result shown in GitHub Actions                                          | Deployment status in AgentOps                  |

Two reasons for this limit:

- The repository contains `Account_Record_Page`. Deploying everything would overwrite later changes made to that page in the org.
- Apex runs with much more power in the org and needs test classes. Many tests also use the daily file allowance (2,500 file versions). Add Apex later as a separate decision.

## What gets built

### 1. Component checks on pull requests

Add `component-checks.yml` and a `package-lock.json`. It runs lint and Jest for changed components, with no Salesforce access. Today's **AgentOps CI** check does not test components at all.

Leave `agentops-ci.yml` and `agentops-inspect.yml` unchanged. AgentOps stores a fingerprint of the approved file and stops if it changes.

Jest only helps when a component has tests, so requirements should ask the Developer for one. A component without tests gets lint only.

### 2. Protection on main

- Require a pull request and the component checks before merging.
- Block force pushes and deletion, with no bypass.
- Do not require an approving review. AgentOps opens pull requests with your GitHub account, and GitHub does not let you approve your own.

### 3. Salesforce sign-in for GitHub

- Create an **External Client App** in myOrg with a certificate. Salesforce [requires this type of app](https://developer.salesforce.com/docs/platform/sfdx-dev/guide/sfdx-dev-auth-jwt-flow.html) for sign-in without a password prompt.
- Allow only one deployment user to use it.
- Preferred user: a new API-only user. Both full Salesforce licenses are in use, but one **Salesforce Integration** license is free. Whether that license can deploy components is not confirmed, so test it first.
- Fallback: your own user. This works with less setup, but a leaked key would then have all your permissions.

### 4. Protected GitHub environment

Create an environment named `salesforce-dev`:

- No required reviewer, because the merge is the approval. You can [add one later](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments) without changing the workflow.
- Only `main` can use it.
- It holds the private key, client ID and username as secrets. Only a job that runs from `main` can read them.

### 5. Deploy workflow

Add `salesforce-deploy.yml`. It starts on a push to `main` that changes a component, and never on a pull request.

1. List the changed component folders. Stop if there are none.
2. Sign in and confirm that the org ID is the expected one.
3. Run a dry run. Stop if it fails.
4. Deploy the same folders from the same commit.
5. Write a summary with the commit, components and deployment ID. Delete the key file.

Only one deployment runs at a time. Permissions are read-only for the repository, and actions and the Salesforce CLI use pinned versions.

AgentOps needs no code change. Its agents already cannot edit files under `.github`.

## Order of work

| Phase | Work                                                              | Who                                        | Done when                                           |
| ----- | ----------------------------------------------------------------- | ------------------------------------------ | --------------------------------------------------- |
| 0     | Finish RUN-000042. Merge and deploy it by hand                    | You                                        | The greeting appears on an Account page             |
| 1     | Test whether the Integration license can deploy                   | You create the user, Claude runs a dry run | You have chosen the deployment user                 |
| 2     | Add component checks, then protect main                           | Claude prepares a pull request, you merge  | A pull request with a failing test cannot be merged |
| 3     | Create the External Client App and environment. Enter the secrets | You, with written steps                    | Only `main` can use the environment                 |
| 4     | Add the deploy workflow                                           | Claude prepares a pull request, you merge  | The tests below pass                                |
| 5     | Update the AgentOps documents and rules                           | Claude                                     | The new rule and its limits are recorded            |

**Do not start phase 2 before RUN-000042 has published.** Any change to `main` makes AgentOps refuse to publish work based on the older commit. The runs still waiting for final approval (RUN-000029, RUN-000030 and RUN-000036) can then no longer publish.

Enter the private key directly in GitHub. Do not paste it into a chat, a requirement or a file in the repository.

## Tests before relying on it

1. Change the text of one component. After the merge it appears in the org.
2. Close a pull request without merging. The org does not change.
3. Merge a component that fails the dry run. The org does not change.
4. Merge a documentation change. No deployment starts.
5. Open a pull request with a failing test. It cannot be merged.
6. Set a wrong expected org ID. The workflow stops before the dry run.
7. Revert test 1. The earlier text returns.

## Undoing a deployment

Revert the pull request on GitHub and merge the revert. The workflow then deploys the earlier version. A component that was new stays in the org until you delete it by hand.

To stop all deployments, disable the workflow or block the deployment user.

## Main risks

| Risk                                                | Control                                        | What remains                                                                                                                                      |
| --------------------------------------------------- | ---------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------- |
| The repository is public and holds a Salesforce key | Environment secrets, main only, protected main | Anyone who can merge to main can deploy                                                                                                           |
| Agent code reaches the org with a defect            | Your review, checks, dry run                   | A dry run proves that it installs, not that it behaves correctly                                                                                  |
| Direct changes in the org are overwritten           | Components only, changed folders only          | Edits made in the org to the same component are lost                                                                                              |
| Salesforce asks the user to verify identity         | Test the sign-in in phase 1                    | [High assurance sessions](https://developer.salesforce.com/docs/platform/sfdx-dev/guide/sfdx-dev-auth-jwt-flow.html) prevent this kind of sign-in |

## Decisions

1. **Deployment approval.** Decided: the merge is the approval. Protection on `main` must therefore be active before the deploy workflow is added.
2. **Deployment user.** Recommended: the API-only user, if phase 1 shows that it works. Decide after phase 1.
3. **Components only.** Recommended for the first version.
