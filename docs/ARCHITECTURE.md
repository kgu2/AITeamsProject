# Architecture

How AgentOps works. For formats, limits and codes see the [reference](REFERENCE.md).

```mermaid
flowchart LR
  U[Person] -->|request, approvals| B[Build tab]
  subgraph SF[Salesforce org]
    B --> E[Workflow engine]
    E --> A[Agents]
    E --> G[Approval gates]
    E --> P[Publication]
  end
  A -->|prompt| O[OpenAI]
  A -->|read only| R[(agentops-sandbox on GitHub)]
  P -->|branch and pull request| R
  R -->|test results| E
  U -->|merges| R
  R -->|GitHub Actions deploys| SF
```

There are two repositories. **AITeamsProject** holds AgentOps itself. **agentops-sandbox** holds the code that the agents build, and the GitHub workflows that test and deploy it. AgentOps never writes to its own repository.

## A run from start to end

1. The person describes a change in the **Build** tab. AgentOps saves it as a requirement and starts a run.
2. The run keeps its own copy of the workflow and the agent settings, and the first agent that reads the repository pins its commit. Later edits do not affect the run.
3. Agents work one after the other. Each gets the requirement and the earlier results, and may ask to read files.
4. The Developer returns a list of changed files. AgentOps checks paths, sizes, secrets and original versions before it accepts the list.
5. GitHub runs lint and the component tests on those files before anybody decides. Problems go back to the Developer at most twice.
6. At an approval the run stops. It uses no job while it waits.
7. The final approval is tied to the exact files by a SHA-256 hash. If anything changes afterwards, publishing is refused.
8. AgentOps creates a new branch and a draft pull request, then waits for the checks on GitHub.
9. If a check fails, an agent analyzes it, the Developer proposes a correction, and the person approves again. At most twice.
10. The person merges. GitHub deploys the change, and the Build tab shows the result.

## Main parts

| Part             | Classes                                                         | Job                                                                            |
| ---------------- | --------------------------------------------------------------- | ------------------------------------------------------------------------------ |
| Screens          | `aiBuild`, `aiRunWorkspace`, `aiMyApprovals` and others         | The Build tab, and detailed screens for administrators                         |
| Engine           | `AIRunService`, `AIWorkflowDispatcher`, `AIOrchestrationEngine` | Runs steps in order, one claim at a time                                       |
| Recovery         | `AIExecutionFinalizer`, `AIRecoveryService`, `AIRetryService`   | Restarts lost work every hour, retries short outages                           |
| Continue         | `AIRunContinuation`                                             | Lets a person do the failed step of a run again                                |
| Notifications    | `AIApprovalNotification`, `AIRunNotification`                   | Tell the person that a build waits, is finished or has stopped                 |
| Shared files     | `AISharedFiles`                                                 | Gives files that were already read to the next agents                          |
| Early tests      | `AIPrecheck`, with `AIWorkspaceInspection`                      | Tests the code before the final approval                                       |
| Agents           | `AIAgentNodeHandler`, `AIToolLoop`, `LLMService`                | Prompt, tool requests, answer                                                  |
| Tools            | `AIToolRegistry`, `AIToolExecutor`, `AIGitHubToolHandler`       | Nine read-only tools, of which the agents use three. Each request is checked   |
| Code changes     | `AIChangeSet`, `AIRepositoryPolicy`                             | Accept or refuse proposed files                                                |
| Approvals        | `AIApprovalService`, `AIPublicationGate`                        | Who may decide, and on exactly what                                            |
| Publication      | `AIGitPublication`, `AIGitPull`                                 | The only code that writes to GitHub                                            |
| Tests and repair | `AICiGate`, `AIRemediation`, `AIFeedback`                       | Wait for GitHub, start a correction                                            |
| Limits           | `AIContextBudget`, `AIUsageBudget`                              | Tokens per request, per run and per month                                      |
| Usage            | `aiOperations`, `AIOperationsService`                           | The Metrics tab. Reads the saved runs and steps, stores nothing itself         |
| Office           | `aiOffice`, `aiOfficeDesk`, `AIOfficeService`                   | The Agent Office tab. Turns the saved steps into scenes, stores nothing itself |
| Storage          | `AIFileCleanup`                                                 | Removes old working Files, keeps approval evidence                             |

## Data

| Object              | One record is                                              |
| ------------------- | ---------------------------------------------------------- |
| `AI_Project__c`     | A GitHub repository, its tests and its monthly budget      |
| `AI_Agent__c`       | An agent: instructions, model and allowed tools            |
| `AI_Workflow__c`    | A version of a workflow. A published version never changes |
| `AI_Requirement__c` | A request from a person                                    |
| `AI_Run__c`         | One attempt to fulfil a request                            |
| `AI_Step_Run__c`    | One step of a run, with its input, result and tokens       |
| `AI_Approval__c`    | One decision, and what was shown to the person             |

All are private. Long texts and code proposals are Salesforce Files attached to the run. Tools are custom metadata (`AI_Tool__mdt`).

## How the engine works

**Claims.** A background job locks the run, takes the next step and writes a random token to it. Before it saves a result, it locks the run again and checks the token. A job that lost its claim cannot overwrite anything, so two jobs never do the same step.

**One job does as much as it safely can.** An agent continues with the next model request or file read in the same job until 30 seconds have passed or a Salesforce limit comes close. Then it saves its state and starts a new job. When a step is finished, the same job claims the next one. This avoids most of the waiting between jobs, see [the effect](QUALITY.md#speed).

**No blind repetition.** A model request whose answer is unknown is never sent again, because it may have been charged and may have given a different answer. The run stops with `EXTERNAL_OUTCOME_UNKNOWN`, and only a person can send the request again with **Continue**. A clear refusal, such as “not available”, is different: nothing was charged, so the same request is sent again after a pause. A lost file read is repeated, because that is harmless. It is repeated only if the saved state says that no model request followed it in the same job.

**Waiting.** Approvals use no job. Checks on GitHub are polled without delay up to 15 times, then once a minute up to 32 times.

**Recovery.** When a job dies, a finalizer records it. Every hour a scheduled job looks for runs without a living job and continues or ends them. A run has two hours of working time, and each approval starts a new two-hour window.

**Continue.** Before each step the run has a saved state. When a step fails, that state is kept. **Continue** loads it and runs the same step in the same run, so approvals, results and the pinned commit stay valid. Used tokens stay counted.

**What this design costs.** If a job dies, the tokens of several requests can be missing from the count. A cancellation takes effect when the current job ends.

## How an agent works

1. AgentOps builds the prompt: fixed instructions first, then the requirement and earlier results, and the changing note about the remaining budget last. The unchanged beginning lets OpenAI reuse earlier input, which makes requests faster and cheaper.
2. The model may ask for tools. Each request is checked against the agent's own list, the project and the pinned commit.
3. If the repository has an `AGENTS.md`, its text is added as reference, not as an instruction to AgentOps.
4. Files that an earlier agent of the run already read come with the first request, as exact copies from the same commit.
5. Files that were already read are not sent twice. If the conversation becomes too long, old listings are shortened first. Instructions, requirements, approved results and the newest files are never shortened.
6. The Developer must read the repository before it may propose a change, and its answer must match a fixed JSON format. If the format is wrong, it gets one more attempt.

## How the early tests work

AgentOps sends the proposed files to the workflow `agentops-inspect.yml` in the sandbox, on the pinned commit.

1. The first job applies the files, compares every byte and returns a patch.
2. The second job downloads the npm packages by their checksums, and then runs lint and the tests in a container without network, keys or write access to the machine.
3. AgentOps checks that the answer belongs to exactly this version, and shows the short messages.

It takes about a minute and a half. The tests run again on the pull request, because code that tests itself could also fake its own result.

## How publishing works

Each phase checks the approval, the File hashes and the repository again, and saves its progress:

1. **Preflight:** the target branch still has the approved commit, and the new branch does not exist.
2. **Branch:** creates `agentops/{requirementId}/{runId}`.
3. **Build:** uploads the files and compares their hashes, then creates one commit.
4. **Publish:** moves the branch to the commit, never with force.
5. **Verify:** compares every changed file with the approved version.

If an answer from GitHub is lost, AgentOps first looks whether the write arrived. If `main` has moved, it stops, and a new run is needed. It never merges, rebases or deletes a branch.

## How the repair works

The repair starts only when a GitHub step with a known name failed and everything else is clear. It stops for a person when the failure is ambiguous, comes from the environment, or is the same as before.

- QA analyzes the error messages, the Developer changes only files of the original proposal, and QA and the reviewer check again.
- The Developer may correct a test that it created in the same run, but may not remove checks from it. Tests that existed before are never changed.
- Every correction needs a new final approval. It is added to the same branch and the same pull request.

## Decisions and their reasons

| Decision                                       | Reason                                                                                                     |
| ---------------------------------------------- | ---------------------------------------------------------------------------------------------------------- |
| Background jobs, not one long transaction      | Salesforce limits the time of a transaction, and a model can take a minute                                 |
| The workflow is data                           | An administrator can change steps without new Apex                                                         |
| Files for large results                        | A text field holds 131,072 characters                                                                      |
| GitHub runs the tests                          | Salesforce cannot run Node or Jest                                                                         |
| Project knowledge stays in the repository      | It is versioned with the code and works with any model                                                     |
| Required checks come from the saved workflow   | An agent cannot waive a check                                                                              |
| The merge is the approval to deploy            | One decision at one place. AgentOps only reads the result                                                  |
| A missed write is better than a double one     | Salesforce and GitHub share no transaction, so an uncertain write is checked, never repeated blindly       |
| Two permission sets                            | People who use AgentOps should not be able to publish workflows                                            |
| The deployment installs its tools in every job | A shared cache would let the job that runs repository code influence the job that holds the Salesforce key |

How these decisions came about is in the [history](HISTORY.md).
