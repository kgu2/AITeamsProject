# Reference

Formats, settings, limits and codes. For how the parts work together see [Architecture](ARCHITECTURE.md).

- [Workflow definition](#workflow-definition)
- [Steps](#steps)
- [Corrections and feedback](#corrections-and-feedback)
- [Tests before the approval](#tests-before-the-approval)
- [Isolated checks](#isolated-checks)
- [Agents](#agents)
- [Tools](#tools)
- [Change set of the Developer](#change-set-of-the-developer)
- [Limits](#limits)
- [Codes](#codes)
- [Apex entry points](#apex-entry-points)

## Workflow definition

```json
{
  "schemaVersion": 1,
  "startNode": "start",
  "nodes": [
    {
      "id": "start",
      "type": "start",
      "label": "Start",
      "config": { "maxTokens": 500000 },
      "transitions": { "success": "analyst" }
    },
    {
      "id": "analyst",
      "type": "agent",
      "label": "Analyst",
      "agentKey": "business_analyst",
      "transitions": { "success": "done", "failure": "failed" }
    },
    { "id": "done", "type": "end", "label": "Done", "outcome": "Completed" },
    { "id": "failed", "type": "end", "label": "Failed", "outcome": "Failed" }
  ]
}
```

Complete examples: [the active build workflow](examples/full-sdlc.json) and [the workflow with isolated checks](examples/isolated-checks.json).

**Rules.** Unknown properties are refused. IDs are unique and have up to 100 characters. Every step must be reachable and must be able to reach an end. Steps cannot form a circle, so corrections are configured instead of drawn. **Max Steps** must fit the longest path including all corrections. **Validate** reports `Path exceeds max steps` when it is too low. **Max Retries** is 0 to 998.

**Versions.** One record is one version. Its key is the family key with `_V` and the number, for example `SPRINT4_FULL_SDLC_V8`. Publishing a version replaces the active one. Published versions cannot be edited or deleted.

## Steps

| Type                | Transitions             | Settings in `config`                                                                                               |
| ------------------- | ----------------------- | ------------------------------------------------------------------------------------------------------------------ |
| `start`             | `success`               | `maxTokens` (default 100,000), and the [feedback limits](#corrections-and-feedback)                                |
| `agent`             | `success`, `failure`    | `agentKey` beside `config`. Optional `feedbackTargets`                                                             |
| `decision`          | `match`, `otherwise`    | `path`, `operator`, `value`                                                                                        |
| `approval`          | `approved`              | `instructions`, `assignment` (`runInitiator` or `specificUser` with `userId`), and the settings below              |
| `publishChanges`    | `success`               | `sourceNodeId`: the approval                                                                                       |
| `createPullRequest` | `success`               | `sourceNodeId`: the publish step. `draft` (default true), `titleTemplate`, `descriptionTemplate`, `contextNodeIds` |
| `runAutomatedTests` | `success`, or `failure` | `sourceNodeId`, `pullNodeId`, `mode`, `minutes` (1 to 30), and the settings below                                  |
| `end`               | none                    | `outcome` beside `config`: `Completed` or `Failed`                                                                 |

**Decisions** compare `requirement.priority`, `requirement.description`, `requirement.acceptanceCriteria`, `requirement.additionalContext`, `outputs.STEP.outcome`, `sequence`, `usage.totalTokens`, `usage.inputTokens` or `usage.outputTokens`. Operators are `equals`, `notEquals`, `greaterThan`, `lessThan` and `exists`. They never read text written by a model.

**Approvals** that publish need `changeSetSourceNodeId`, the Developer step. Every path to the approval must pass that step.

**Tests** watch the checks of the pull request with `"mode": "MONITOR_EXISTING_RUN"`. `DISPATCH_WORKFLOW` starts a workflow on GitHub instead and must be allowed in the project.

## Corrections and feedback

There are four independent ways to go back. The fourth are the [tests before the approval](#tests-before-the-approval).

**1. A person asks for changes.** In the approval step:

| Setting                | Meaning                                                                |
| ---------------------- | ---------------------------------------------------------------------- |
| `allowRevision`        | Shows **Ask for changes**                                              |
| `revisionTargetNodeId` | The agent that gets the comment. It and every agent after it run again |
| `maxRevisions`         | 1 to 10, default 3                                                     |

**2. A check on GitHub fails.** In the `runAutomatedTests` step:

| Setting          | Meaning                                                        |
| ---------------- | -------------------------------------------------------------- |
| `failurePolicy`  | `START_REMEDIATION`. Without it the run stops                  |
| `failedStep`     | One to five exact step names from the checks file, with commas |
| `analysisNodeId` | The reviewing agent that analyzes the error                    |
| `maxCorrections` | 1 to 3, default 3                                              |

**3. An agent or the isolated QA finds a defect.** `feedbackTargets` in the config of the source maps a kind of problem to the step that fixes it:

```json
{
  "feedbackTargets": {
    "implementation": "dev",
    "design": "design",
    "requirement": "ba"
  }
}
```

AgentOps picks the target from this map. An agent can only name the kind. Without a target, or when the feedback contradicts itself, the run asks the last approver. Limits are set in the start step:

| Setting             | Range | Default | Counts                     |
| ------------------- | ----- | ------- | -------------------------- |
| `maxFeedbackCycles` | 1–10  | 3       | Automatic returns          |
| `maxAgentRuns`      | 1–200 | 24      | All agent steps of the run |
| `maxExternalRuns`   | 1–200 | 20      | All GitHub jobs of the run |

An approval uses either `allowRevision` or `feedbackTargets`. Feedback cannot be combined with the repair after publication.

## Tests before the approval

The step after the Developer runs lint and the component tests on the proposed files, on a fresh GitHub machine without network and without keys. Nothing is published for it.

```json
{
  "id": "precheck",
  "type": "runAutomatedTests",
  "label": "Test Before Approval",
  "transitions": { "success": "qa" },
  "config": {
    "inspect": true,
    "changeSetSourceNodeId": "developer",
    "mode": "DISPATCH_WORKFLOW",
    "correlation": true,
    "validation": "install,lint,unit",
    "repairs": 2
  }
}
```

- `repairs` (0 to 3) is what makes it this kind of step. It says how often problems go back to the Developer. The same problem twice in a row does not go back again. These corrections do not count against **maxRevisions**.
- The step never stops a run. Its result is **Tests passed**, **Tests failed** or **Tests not run**. QA and the Code Reviewer read it, and the approval page shows it with the messages.
- It must come directly after the Developer. GitHub has ten minutes to answer.
- Corrections of an open pull request are not tested here, because the pull request has its own checks.
- Apex is not tested. Its syntax is checked on the pull request, and its tests run after the merge.

It needs the policy **Isolated workspace checks** in the project, see [Setup](SETUP.md#4-project).

## Isolated checks

A stricter form of the same checks, used by no active workflow. Here a failed check stops the run or blocks the approval. It is proven live once (RUN-000036 and RUN-000037) for plain JavaScript modules. Its automatic correction refuses Lightning components.

| Setting in `runAutomatedTests`     | Effect                                                   |
| ---------------------------------- | -------------------------------------------------------- |
| `inspect: true`                    | Uses the isolated machine                                |
| `changeSetSourceNodeId`            | Applies the Developer's files and confirms the result    |
| `validation: "syntax,?lint"`       | Runs fixed operations. `?` marks optional ones           |
| `autoDebug: true`, `revisionLimit` | Sends a failed check back to the Developer, 1 to 3 times |
| `qaSourceNodeId`                   | Runs the test cases that the QA Engineer planned         |

Operations are `install`, `build`, `unit`, `lint`, `analyze` and `syntax`. No other command can run, and the code runs without network and without keys.

**Acceptance criteria** for QA need one line each, at most five: description, module, arguments, expected result.

```text
Increment a positive number | probe.js | [2] | 3
```

**To use it:** set up the project as for the tests before the approval, then publish [the example](examples/isolated-checks.json) with 150 maximum steps.

## Agents

| Key                  | Role                                 | Output            |
| -------------------- | ------------------------------------ | ----------------- |
| `business_analyst`   | Requirements and acceptance criteria | Text              |
| `solution_architect` | Design and list of files             | Text              |
| `developer`          | The change itself                    | GitHub Change Set |
| `qa_engineer`        | Checks, and analyzes failed checks   | Text              |
| `code_reviewer`      | Reviews the code                     | Text              |

They are records and can be edited in **Agent Builder**. An empty **Model** means `gpt-6-luna`. Their instructions and tools are also in git, in [config/agents.json](../config/agents.json). After an edit in the org run `node scripts/agents.mjs pull` and commit the file. Grant read tools to every agent that should see the repository. The Developer must have at least one tool that reads files.

**Shared files.** The exact text of files that one agent read is given to the next agents of the run with their first request, up to 60,000 characters, together with the file list. They still can read more.

## Tools

An agent can use a tool only if it is selected in **Agent Builder**. All tools read the connected project at the pinned commit. The five agents use only the first three. The `github_` tools do the same in other words and only made the prompts longer.

| Tool                         | Arguments                | Result                                                                                                             |
| ---------------------------- | ------------------------ | ------------------------------------------------------------------------------------------------------------------ |
| `list_files`                 | optional `path`          | Every file below the path if there are at most 100, marked `complete`. Otherwise only the direct files and folders |
| `read_file`                  | `path`                   | The text of a file, with its blob SHA                                                                              |
| `search_code`                | `query`, optional `path` | Matching paths and lines. Reads at most five files per search                                                      |
| `github_get_repository`      | none                     | Repository details                                                                                                 |
| `github_list_branches`       | none                     | Names, at most 300                                                                                                 |
| `github_get_branch`          | optional `branch`        | The target branch and its commit                                                                                   |
| `github_list_directory`      | optional `path`          | Direct files and folders                                                                                           |
| `github_read_file`           | `path`                   | The text of a file                                                                                                 |
| `github_get_repository_tree` | optional `recursive`     | The file tree                                                                                                      |
| `request_validation`         | `operation`              | Asks for an optional check of the isolated workflow                                                                |

**Add a tool:** write a handler that implements `AIToolHandler` and register its key in `AIToolRegistry.handler`. Add an inactive `AI_Tool__mdt` record with a closed input schema. Test refusals as well as success. Then activate and grant it. A record alone cannot add new code, and tools that write are refused.

## Change set of the Developer

The Developer answers with this JSON. All fields are required.

```json
{
  "schemaVersion": "1",
  "changeSetId": "hello-text",
  "summary": "Adds a second line.",
  "commitMessage": "Add second line to helloRecord",
  "tests": "Jest test updated.",
  "limitations": "None.",
  "files": [
    {
      "operation": "UPDATE",
      "path": "force-app/main/default/lwc/helloRecord/helloRecord.html",
      "originalSha": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      "content": "<template></template>\n"
    }
  ]
}
```

`operation` is `CREATE` (without `originalSha`), `UPDATE` or `DELETE` (without `content`). If the change cannot be made, `files` is null and the reason is in `limitations`.

**Refused files:** hidden folders such as `.github`, `AGENTS.md`, `package.json`, lint, Jest and project settings, names that suggest a secret, symbolic links and binary files. Allowed are `cls`, `trigger`, `js`, `ts`, `css`, `html`, `xml`, `json`, `md`, `txt`, `java`, `py`, `csv`, `yaml` and `yml`.

## Limits

| What                      | Limit                                                                                                                                               |
| ------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| Change                    | 1 to 5 files, 20,000 bytes each, 50,000 in total. One commit                                                                                        |
| One agent step            | 8 model requests, 15 tool calls, 10 calls per answer, 2 retries                                                                                     |
| One model request         | 120,000 tokens as estimated, up to 24,000 of them for the answer. The estimate counts 3 bytes as one token, which is still higher than the real use |
| One file read             | 20,000 characters, or 8,000 when several long files are read together                                                                               |
| Repository                | 500 entries for a full tree, 256 KB per answer from GitHub                                                                                          |
| Run                       | 2 hours of work between approvals, `maxTokens` of the workflow                                                                                      |
| Month                     | **Monthly Token Budget** of the project. Warning at 80%                                                                                             |
| Waiting for GitHub checks | 15 polls without delay, then 32 polls at the project's interval, within `minutes`                                                                   |
| OpenAI is not available   | 5 more attempts after 1, 2, 5, 10 and 10 minutes. Then the run stops and can be continued                                                           |
| Other outages             | First after one minute, then doubling up to an hour                                                                                                 |
| Continue a failed run     | Within 7 days, at most 10 attempts of one step                                                                                                      |
| Result of a step          | 500,000 characters. Above 32,000 it becomes a File                                                                                                  |
| Chained background jobs   | 1,000 per run                                                                                                                                       |

## Codes

The most common codes are in the [user guide](GUIDE.md#when-something-stops). More of them:

| Code                                                           | Meaning                                                   | Next step                                   |
| -------------------------------------------------------------- | --------------------------------------------------------- | ------------------------------------------- |
| `NOT_AUTHORIZED`, `INACTIVE_TOOL`                              | The agent may not use this tool                           | Check its tools in Agent Builder            |
| `REPOSITORY_READ_REQUIRED`                                     | The Developer proposed a change without reading           | Start again                                 |
| `REPEATED_TOOL_CALL`, `TOOL_CALL_LIMIT`, `MODEL_ROUND_LIMIT`   | The agent used up its tool calls                          | Ask for a smaller change                    |
| `RESTRICTED_PATH`, `SENSITIVE_…`                               | A protected file, or text that looks like a secret        | Make that change by hand                    |
| `PROJECT_CHANGED`, `CI_POLICY_CHANGED`                         | The project's settings changed during the run             | Start again                                 |
| `REVISION_LIMIT`, `EXECUTION_BUDGET`, `STEP_LIMIT`             | All corrections or steps are used                         | Look at the last result, then start again   |
| `REPEATED_FAILURE`, `REPEATED_CORRECTION`, `REPEATED_FEEDBACK` | The correction changed nothing                            | Describe the problem in a new request       |
| `HUMAN_REQUIRED`                                               | The analysis wants a person to decide                     | Read the analysis                           |
| `REVIEW_REFRESH_REQUIRED`, `IMPLEMENTATION_CHANGED`            | The approval screen is out of date                        | Reload the page                             |
| `MISSING_…`, `STALE_…`, `BLOCKING_FINDINGS`                    | A required check is missing or belongs to another version | Ask for changes or start again              |
| `ARTIFACT_REPLACED`, `ARTIFACT_CHANGED`, `INVALID_BINDING`     | An approved File was changed                              | Start again                                 |
| `BRANCH_EXISTS_START_NEW_RUN`, `UNEXPECTED_BRANCH_HEAD`        | Somebody else wrote to the branch                         | Inspect it on GitHub, then start again      |
| `CONTENT_MISMATCH`, `COMPARE_MISMATCH`, `PR_FILES_MISMATCH`    | GitHub holds something other than the approved files      | Do not merge                                |
| `HTTP_503`, `HTTP_429`, `CONNECT_FAILED`                       | OpenAI or GitHub was not available, also after waiting    | Choose **Continue** later                   |
| `INFRASTRUCTURE`                                               | An isolated check could not run                           | Check Remote Site Settings and GitHub       |
| `REGEX_LIMIT_OUTCOME_UNKNOWN`                                  | A job ended while a model request was open                | Check the usage at OpenAI, then start again |

If only the pull request failed after a successful publication, open that step in **Run Monitoring** and choose **Retry Pull Request**.

## Apex entry points

| Call                                                                | Purpose                                   |
| ------------------------------------------------------------------- | ----------------------------------------- |
| `AIRunService.initialize(requirementId)`                            | Creates a run                             |
| `AIWorkflowDispatcher.start(runId)`                                 | Starts it, in the same transaction        |
| `AICancellationService.cancel(runId)`                               | Stops it                                  |
| `AIRunService.resume(runId)`                                        | Continues a failed run at the failed step |
| `AIApprovalService.approve(approvalId, comments)`                   | Decides, only as the assigned reviewer    |
| `AIWorkflowService.publish(id)`, `.cloneDraft(id)`, `.archive(id)`  | Manages versions                          |
| `AIGitHubConnection.verifyUser()`, `.verifyRepository(owner, repo)` | Checks the GitHub key                     |
| `Database.executeBatch(new AIFileCleanup(), 1)`                     | Cleans up now                             |
