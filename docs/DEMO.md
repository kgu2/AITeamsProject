# Demo script

**Time:** about 12 minutes, of which 3 to 5 are waiting. **You need:** a user with AgentOps access in the org, and permission to merge in [agentops-sandbox](https://github.com/kgu2/agentops-sandbox).

One run uses about 100,000 tokens of the OpenAI account.

## Before you start

1. Open **App Launcher → AgentOps → Build**. You should see "What do you want to build?". A message about the token budget or a missing project means that the setup is not complete.
2. Check that no other run is waiting for approval. Merging anything makes older unfinished work invalid.
3. Open the sandbox on GitHub in a second tab.

Have a finished build ready as well. If the live run is slow, open it from **Your builds** and continue from there.

## 1. Ask for something (1 minute)

Paste this into the box and choose **Build it**:

> Create a new Lightning component named orderTotal. The user enters a quantity and a unit price. It shows the total with two decimals, for example "Total: 30.00". Include a Jest test. Available on app pages. Change no other component.

Say: "I described what I want. I did not choose a model, a file or a workflow."

Use a new name every time. AgentOps refuses to create a component that already exists.

## 2. Approve the requirements (2 minutes)

The Business Analyst writes what will be built. Read the short version and choose **Approve**.

Say: "Nothing continues without me. I can also ask for changes in my own words."

## 3. Approve the design (2 minutes)

The Solution Architect reads the repository first, then lists the files. Check that only the new component is named. Choose **Approve**.

## 4. Approve the exact code (3 minutes)

The Developer writes the code. QA and the Code Reviewer check it. Their objections appear first.

Open the code and the test. Then choose **Approve**.

Say: "This approval is tied to these exact files. If anything changes after it, AgentOps refuses to publish."

## 5. See the pull request and the tests (3 minutes)

AgentOps creates a branch and a draft pull request and waits for the checks on GitHub. Choose **Open the pull request** when the page shows that the build is finished.

Say: "AgentOps stops here. It cannot merge, and it cannot write to `main`."

If a check fails, AgentOps analyzes the error, proposes a correction and asks you to approve again.

## 6. Merge and see it in Salesforce (3 minutes)

1. On GitHub choose **Ready for review**, then **Merge pull request**.
2. Go back to the Build tab. It changes from **Deploying** to **Deployed**.
3. In **Setup → Lightning Components**, open the new component.

## If something goes wrong

| You see                                   | Do this                                                                        |
| ----------------------------------------- | ------------------------------------------------------------------------------ |
| The build stopped                         | Read the reason on the page, then choose **Try again** or **Edit the request** |
| "This project has used its token budget"  | Raise **Monthly Token Budget** on the AI Project                               |
| The project changed or access was removed | Somebody merged or changed the project settings. Start again                   |
| **Failed** after the merge                | Open the deployment from the page. Salesforce was not changed                  |
| A step does not move for an hour          | The hourly recovery job restarts it. **Run Monitoring** shows every step       |

## After the demo

Revert the merge on GitHub to restore the sandbox. A new component stays in the org until you delete it in Setup.

## Questions you may get

- **Could it damage production?** It is connected to one Developer Edition org. The deployment stops if it signs in to any other org.
- **What if the model writes bad code?** Two agents review it, tests run, and you approve and merge. It can still be wrong. In the [measurement](QUALITY.md), 1 of 10 proposals had a real defect that every agent missed and a person found.
- **What does it cost?** About 100,000 tokens and 3 to 4 minutes of work per small component, without your own reading time.
- **Can it write Apex too?** Yes, it has delivered one class with its test. It is less reliable than components, because the agents cannot compile Apex. Show a component in the demo.
