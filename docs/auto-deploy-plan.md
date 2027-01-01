# Auto-deploy plan

December 31, 2026 · **Working.** Merging pull request 5 deployed `helloRecord` to myOrg (`0Afaj00000wz8SHCAY`), and the component in the org equals `main`. The first two attempts stopped at the sign-in because of the GitHub secrets, and changed nothing in Salesforce.

## Goal

After you merge a pull request into `main` of `kgu2/agentops-sandbox`, GitHub Actions deploys the changed Salesforce files to myOrg. You still approve the code and merge it. The merge is the approval to deploy, and there is no second prompt.

```text
AgentOps opens a draft pull request   (exists today)
  → component checks run on GitHub    (new)
  → you review and merge              (stays manual)
  → dry run, then deploy to myOrg     (new, starts by itself)
```

Since pull request 8 the deployment covers all of `force-app` except access settings and deletions. See [scope](#scope).

This replaces the earlier project rule against automatic deployment. It covers the Developer Edition org only, never production.

## Scope

| Included                                              | Not included                                                       |
| ----------------------------------------------------- | ------------------------------------------------------------------ |
| Every changed file under `force-app`, including pages | Access and security settings, such as profiles and permission sets |
| Apex, only when the change includes a test class      | Deleting anything from the org                                     |
| A manual **Run workflow** button to redeploy          | Automatic merging                                                  |
| Result in GitHub Actions and in the **Build** tab     | Production orgs                                                    |

The first version deployed components only. In pull request 7 the component reached the org but the page that switched its color on did not, so the change had no visible effect. The owner then chose the wider scope.

Files that are left out are listed as **Not deployed** in the run and in the Build tab.

**Protection against overwriting.** Before it deploys, the workflow compares each file in the org with the version in `main` before the merge. If someone changed it in Salesforce, the deployment stops with **Changed in Salesforce**. To continue, copy the org change into the repository, or start the workflow by hand with **overwrite**.

## What gets built

### 1. Component checks on pull requests

Add `component-checks.yml` and a `package-lock.json`. It runs lint and Jest for changed components, with no Salesforce access. Today's **AgentOps CI** check does not test components at all.

Leave `agentops-ci.yml` and `agentops-inspect.yml` unchanged. AgentOps stores a fingerprint of the approved file and stops if it changes.

Jest only helps when a component has tests, so requirements should ask the Developer for one. A component without tests gets lint only.

### 2. Protection on main (skipped)

The owner chose on December 31, 2026 not to protect `main`. The deploy workflow therefore runs the component checks itself before it deploys. Anyone with write access can still push code to `main` and so deploy it. The settings below can be added at any time.

- Require a pull request and the component checks before merging.
- Block force pushes and deletion, with no bypass.
- Do not require an approving review. AgentOps opens pull requests with your GitHub account, and GitHub does not let you approve your own.

### 3. Salesforce sign-in for GitHub (done)

- myOrg has an External Client App named **GitHub Deploy**. It uses a certificate and has API access only. Refresh tokens expire immediately.
- Only users with the permission set **GitHub Deploy** can sign in through it. It is assigned to the owner alone and grants nothing else.
- The owner chose to use their own user instead of an API-only user. A leaked key would therefore have the permissions of a System Administrator.
- The certificate expires on **December 31, 2027**. Deployments stop then until it is replaced.
- Tested with a dry run of `helloRecord`, `0Afaj00000wygezCAA`. Nothing was deployed.

To cut off access, remove the permission set from the user or delete the app.

### 4. Protected GitHub environment

Create an environment named `salesforce-dev`:

- No required reviewer, because the merge is the approval. You can [add one later](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments) without changing the workflow.
- Only `main` should be able to use it. **Not set yet**, checked December 31, 2026.
- It holds the private key, client ID and username as secrets. With the rule above, only a job that runs from `main` can read them.

### 5. Deploy workflow

Add `salesforce-deploy.yml`. It starts on a push to `main` that changes `force-app`, and never on a pull request.

1. List the files changed since the last successful deployment. Stop if there are none.
2. Run lint and Jest, without access to the Salesforce key. Stop if they fail.
3. Sign in and confirm that the org ID is the expected one.
4. Run a dry run. Stop if it fails.
5. Compare with the org, then deploy the same files from the same commit.
6. Write a summary with the commit, files and deployment ID. Delete the key file.

Only one deployment runs at a time. Permissions are read-only for the repository, and actions and the Salesforce CLI use pinned versions.

AgentOps only reads the result. Its agents already cannot edit files under `.github`.

## Order of work

| Phase | Work                                                   | Who                              | Done when                                |
| ----- | ------------------------------------------------------ | -------------------------------- | ---------------------------------------- |
| 0     | RUN-000042                                             | Cancelled by the owner           | Closed                                   |
| 1     | Choose the deployment user                             | Owner chose their own user       | Closed                                   |
| 2     | Add component checks. Protection on main skipped       | Done in pull request 3           | Both checks passed on GitHub             |
| 3     | Create the app, the GitHub environment and the secrets | Done, except the rule for `main` | Only `main` can use the environment      |
| 4     | Add the deploy workflow                                | Done in pull request 4           | The tests below pass. They do            |
| 5     | Update the AgentOps documents and rules                | Part of Sprint 8                 | The new rule and its limits are recorded |

Any change to `main` makes AgentOps refuse to publish work based on the older commit. RUN-000029, RUN-000030 and RUN-000036 can no longer publish.

The private key exists only as a GitHub secret. The local copy was deleted. To replace it, create a new key and certificate.

## Tests before relying on it

All eight passed on GitHub on December 31, 2026. After each one the component was read back from the org.

| Test                                        | Expected                    | Result                                                                                                             |
| ------------------------------------------- | --------------------------- | ------------------------------------------------------------------------------------------------------------------ |
| 1. Change the text of a component           | It appears in the org       | Passed with pull requests 5, 7, 8 and 18                                                                           |
| 2. Close a pull request without merging     | The org does not change     | Passed with eight pull requests                                                                                    |
| 3. Merge a component that fails the dry run | The org does not change     | Passed, commit `56df43b`. Message: "The dry run failed. Salesforce was not changed."                               |
| 4. Merge a documentation change             | No deployment starts        | Passed, commit `72e1c58`                                                                                           |
| 5. Merge a component with a failing test    | Nothing is deployed         | Passed, commit `a159fa5`. The job with the Salesforce key did not start                                            |
| 6. Set a wrong expected org ID              | It stops before the dry run | Passed with pull request 14. Message: "Signed in to an unexpected org". The Build tab showed **Deployment failed** |
| 7. Revert test 1                            | The earlier text returns    | Passed, commit `e795242`                                                                                           |
| 8. Merge Apex that fails its own test       | The org does not change     | Passed, commit `b3935fd`. The message names the two failed tests                                                   |

**Apex.** Pull requests also check the syntax of Apex classes and triggers, without access to Salesforce. Everything else about Apex, including its tests, is checked by the dry run after the merge. If that fails, Salesforce stays as it was, and the message names the class and the line.

**After a failure.** The next merge also delivers everything since the last successful deployment. So a merge with an error blocks later ones until the error is corrected or reverted.

The changes made for tests 3, 5, 6 and 8 were undone afterwards. Pull request 8 also deployed a Lightning page. The plan and comparison logic has 6/6 local tests.

## Undoing a deployment

Revert the pull request on GitHub and merge the revert. The workflow then deploys the earlier version. A component that was new stays in the org until you delete it by hand.

To stop all deployments, disable the workflow or block the deployment user.

## Main risks

| Risk                                                | Control                                 | What remains                                                                                                                                      |
| --------------------------------------------------- | --------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------- |
| The repository is public and holds a Salesforce key | Environment secrets, main only          | Anyone who can merge to main can deploy                                                                                                           |
| Agent code reaches the org with a defect            | Your review, checks, dry run            | A dry run proves that it installs, not that it behaves correctly                                                                                  |
| Direct changes in the org are overwritten           | The deployment compares first and stops | A change made between the comparison and the deployment is lost                                                                                   |
| Salesforce asks the user to verify identity         | Test the sign-in in phase 1             | [High assurance sessions](https://developer.salesforce.com/docs/platform/sfdx-dev/guide/sfdx-dev-auth-jwt-flow.html) prevent this kind of sign-in |

## Decisions

1. **Deployment approval.** Decided: the merge is the approval. `main` is not protected, by the owner's choice.
2. **Deployment user.** Decided: the owner's own user.
3. **Scope.** Decided after pull request 7: everything in `force-app` except access settings and deletions.
