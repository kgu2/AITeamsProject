# Sprint 7 — Isolated execution

[Sprint review, test evidence, open issues and the end-to-end test script](SPRINT_7_REVIEW.md)

## Step 7.7 — Final approval and publication

[Example definition](workspace-publication.json) · [Implementation status and file inventory](IMPLEMENTATION_STATUS.md) · [GitHub publication](github-publication.md) · [Pull requests](github-pull-requests.md)

A final approval now covers one exact implementation and the evidence for it. The existing publication service writes that implementation to a feature branch and confirms that GitHub holds the same content. If anything changed after approval, it stops. AgentOps does not merge pull requests or deploy metadata.

### Workflow

Requirement → Business Analyst → Solution Architect → design approval → Developer → application and validation → independent QA → Code Reviewer → **final approval → Publish Approved Changes → Create Pull Request** → Completed.

No new step type or configuration key was added. The two publication steps are those from Sprint 5. They can now follow inspected workflows, including runs with corrections (Step 7.4), QA (Step 7.5) and feedback (Step 7.6). Workflows without publication steps can still publish manually from the approval after the run completes.

### Which checks are required

Apex derives the checks from the workflow version saved with the run. Agent output cannot add, remove or waive one.

| Step in the workflow | Readiness check |
| --- | --- |
| Approval before the Developer | The design approval exists, is approved and is current |
| Inspected application of the Developer change set | The change set was applied to the pinned base |
| The same step with `validation` | Validation passed for this change set and base |
| Independent QA gate | QA passed for this patch, with no unresolved blocking defect |
| Reviewing agent with `feedbackTargets` | The review completed for this patch, with no blocking finding |
| Other agent after the Developer | Shown as *Read by approver*. Its text is not machine evidence |

A workflow without QA does not need QA evidence. If a workflow contains a validation, QA or review step, every route to a publishing approval must pass it. Otherwise the workflow cannot be published (`PUBLICATION_GATE_ORDER`). An approval that comes before one of its required checks cannot authorize publication.

### Implementation identity

When the final approval opens, `AIPublicationGate` records these values and one SHA-256 fingerprint over them:

- run, requirement, workflow version and workflow hash
- repository ID, owner, name, target branch, base commit and base tree
- Developer step, implementation number, change-set File version and hash
- applied patch File version and hash
- expected repository tree, computed by the isolated runner after applying the change set
- validation report, QA report and review Files with their hashes
- every readiness check with its step and evidence, plus the feature branch name

The record uses the existing `AI_Approval__c.Git_State__c` field and Salesforce Files. The approver, decision, comments and time stay in their existing approval fields. Earlier approvals are not changed.

To rebuild the implementation independently, check out the base commit and apply the patch File. `git write-tree` must return the expected tree.

### Final approval screen

The approval panel shows readiness, implementation number, workflow version, identity, repository, branch, base commit, requirement, approved solution, validation checks, QA cases by criterion, defects, review findings, revision history, limitations, the validated Git diff and changed files side by side. Approve, Reject and Request Changes work as before.

Approve sends the identity shown on the screen. The server compares it with the saved identity, compares the saved identity with the live run, and rereads the evidence before it accepts the decision. A screen that shows an earlier implementation gets `REVIEW_REFRESH_REQUIRED`. Reject and Request Changes stay available when a check is blocked.

### Publication

Each phase is a separate transaction with a saved checkpoint.

| Phase | Checks and work |
| --- | --- |
| Preflight | Approver, run, project, workflow, required checks, File hashes, repository ID, target commit and tree. Confirms that the feature branch does not exist and records that before the first write |
| Branch | Creates `agentops/{requirementId}/{runId}` at the approved base |
| Build | Uploads the approved files. Each GitHub blob ID must equal the ID computed in Salesforce. The new tree must equal the expected tree before a commit is created |
| Publish | Moves the feature branch to the commit without force |
| Verify | Compares head, commit, single parent, tree and the status and content ID of every changed file |

Approval, identity and evidence are checked again in every phase. The pull request step repeats the content comparison on the files GitHub reports. No agent runs after approval, and QA test files are never part of the change set.

The pull request states which validation checks ran and passed, the QA result for each criterion, the review outcome, what was not executed, the approval reference and the identity. Logs, test inputs, Salesforce links and approver names are left out. The author of a requirement decides what appears in its name, description and criteria, so review those before approving publication to a public repository.

### When the target branch moves

A target branch that differs from the approved base stops publication with `BASE_ADVANCED_REFRESH_PROPOSAL`. AgentOps does not rebase, merge or regenerate. The approval stays valid only for its recorded base.

To continue, start a new run from the same requirement. It pins the new base and repeats design, validation, QA, review and approval. Feature branches that were already created are left unchanged for inspection.

### Recovery

| Interruption | What happens on the next attempt |
| --- | --- |
| Before the branch is created | Preflight or Branch repeats |
| Branch created, response lost | Continues only if Preflight had confirmed that the branch was absent and its head still equals the approved base |
| Some files uploaded | Build repeats. Identical content produces the same Git objects |
| Commit created or branch updated, response lost | Compares the branch with the saved commit. A match continues without a second commit |
| Pull request created, response lost | Finds it by branch, execution marker, commit and files. A match is adopted |
| Branch or pull request has other content | Stops and leaves it unchanged |

One job owns a publication at a time. Repeated or concurrent requests cannot start a second one. Salesforce and GitHub share no transaction, so an outside change between a check and a write is still possible. Verify detects it afterward.

### Publication result

A `publication-result.json` File on the run records the status, identity, approval, repository, base, branch, commit, tree, pull request, integrity checks and any error. Run Monitoring links to it from the publication and pull request steps. `Published` or `Pull request open` never means merged. Use **Refresh Pull Request Status** to see a merge that someone made on GitHub.

### Security

- Only the assigned approver can approve. Only the same user, with project edit access, can publish.
- Agents have no approval or publication tool.
- GitHub Actions runners receive no publication credential. The existing Named Credential stays in Salesforce.
- Publication is limited to the project's connected repository and one derived feature branch. Protected branches and the default branch are refused as publication targets.
- No object, field, permission set or credential was added.

### Main problem codes

| Code | Meaning and next step |
| --- | --- |
| `MISSING_…`, `STALE_…`, `BLOCKING_FINDINGS` | A required check is absent, belongs to another implementation or is blocked. Request changes or start a new run |
| `REVIEW_REFRESH_REQUIRED`, `IMPLEMENTATION_CHANGED` | The screen or saved identity is out of date. Refresh the review |
| `APPROVAL_RENEWAL_REQUIRED` | The approval was given before Step 7.7, in a workflow with required checks. Start a new run |
| `ARTIFACT_REPLACED`, `ARTIFACT_CHANGED`, `DEBUG_ARTIFACT_CHANGED`, `INVALID_BINDING` | A File or saved identity changed after approval. Start a new run |
| `BASE_ADVANCED_REFRESH_PROPOSAL` | The target branch moved. Start a new run |
| `BRANCH_EXISTS_START_NEW_RUN`, `UNEXPECTED_BRANCH_HEAD` | The feature branch was not created by this publication or has other commits. Inspect it, then start a new run |
| `CONTENT_MISMATCH`, `COMPARE_MISMATCH`, `PR_FILES_MISMATCH` | GitHub content differs from the approved content. Do not merge |

### Manual verification for Step 7.7

1. From AITeamsProject run `npm.cmd run test:unit -- --skipApiVersionCheck` and `node --test scripts/verify-workspace.cjs`.
2. Run `sf apex run test --target-org myOrg --tests AIPublicationGateTest --tests AIGitPublicationTest --tests AIGitPullTest --result-format human --wait 20`. These tests use fixed GitHub responses.
3. Record `git -C agentops-sandbox ls-remote origin`. In AI Projects confirm that the sandbox is Connected and shows a verified testing policy. The sandbox workflow did not change, so its approved fingerprint stays valid.
4. In the workflow workspace use **Final approval and publication demo**, or create a draft with Max Steps 150 from [the example](workspace-publication.json) and publish it.
5. Create a requirement on the sandbox project with the fields shown after this list, then submit and run. Approve the design if it lists only the requested file.
6. At final approval compare the readiness list, identity, base commit, diff, QA case and limitations with the source steps in the run timeline.
7. **Stale screen.** Keep this approval open in a second browser tab. In the first tab request changes, wait for the new final approval, then try to approve in the second tab. Expect a refusal.
8. Approve the current version. Publication and the draft pull request follow automatically. Wait for Completed.
9. Compare GitHub with the approval: one commit, parent equal to the base commit, only the approved files, tree equal to the expected tree in the publication result. Read the pull request text for anything that should not be public.
10. Run `git -C agentops-sandbox ls-remote origin` again. Expect one new `agentops/…` branch and one new pull request. Main must be unchanged. Do not merge.
11. **Drift.** This needs a commit on the sandbox main branch, so do it only with the owner's agreement. Take another run to final approval, add a commit to main, then approve. Expect `BASE_ADVANCED_REFRESH_PROPOSAL`, no branch and no pull request.
12. **Replaced implementation.** On another waiting run upload a new version of the change-set File from the approval, then refresh the review. Expect `ARTIFACT_REPLACED` and a disabled Approve button. Approving from a screen opened earlier is refused with the same code. Nothing is published.

Fields for step 5. If probe.js already exists on main, use another file name throughout.

```text
Description
Create one new file, probe.js, at the repository root. Its content is exactly two lines, ending with a newline: the comment line // Adds two to a number. and then module.exports = n => n + 2; No other file is in scope: no tests, package.json, workflow or documentation changes.

Acceptance Criteria
Add two to a number | probe.js | [2] | 4

Additional Context
The repository has no probe.js and nothing else in it is relevant. No agent needs more than one repository lookup, and no agent should repeat a lookup. The Business Analyst restates the requirement in at most 100 words. The Solution Architect writes a design of at most 100 words that quotes the two lines and lists probe.js as the only affected file.
```

### Live results

Passed on December 31, 2026 in RUN-000037. The approved implementation was published as one commit in [draft pull request 2](https://github.com/kgu2/agentops-sandbox/pull/2). Its base, file and tree equal the approved values, and main did not change. The used approval could not approve or publish again. Drift, a replaced artifact and publication recovery were not run live. See the [Sprint 7 review](SPRINT_7_REVIEW.md#live-results).

### Limits of this step

- The approver must be the user who started the run.
- If the publication step stops with a permanent error, the run ends and a new run is needed. Only the pull request step has its own retry.
- A project has one testing policy. A project that uses the inspection workflow cannot also run post-publication CI from the same policy. The pull request says that no checks ran on its branch.
- Only regular text files within the existing publication limits are supported: up to five files and 20,000 bytes each.
- A run that needs QA cannot have an approval with a change-set source before the QA step.

## Step 7.6 — Agent feedback and revision loops

[Example definition](workspace-feedback.json) · [Implementation status and file inventory](IMPLEMENTATION_STATUS.md)

A QA gate, a reviewing agent, the Developer or a human approver can send structured feedback to an earlier agent in the same run. The existing engine then reruns that agent and every step that depends on it. The feature is opt-in. Workflows without `feedbackTargets` keep their previous behavior, including `allowRevision` approvals.

### Configuration

Add `feedbackTargets` to the `config` of a source step. It maps a feedback category to a stable workflow step ID.

```json
{
  "feedbackTargets": {
    "implementation": "dev",
    "design": "design",
    "requirement": "ba"
  }
}
```

| Source step | Allowed categories | Notes |
| --- | --- | --- |
| Independent QA gate | implementation | Only observed defects are routed. |
| Reviewing text agent | implementation, design, requirement | The agent must return the review schema below. |
| Developer | design, requirement | Used when the Developer reports `CONFLICTING_SCOPE` or `MISSING_DETAILS`. |
| Approval | implementation, design, requirement | Adds Request Changes with a choice of target. `maxRevisions` is 1–10, default 3. Cannot be combined with `allowRevision`. |

Set the run limits on the start step.

| Key | Range | Default | Counts |
| --- | --- | --- | --- |
| `maxFeedbackCycles` | 1–10 | 3 | Automatic cycles, including pauses for a human answer |
| `maxTokens` (existing) | 1–100000000 | 100000 | All model tokens in the run. The example sets 400000, because each Developer request reserves about 33000 tokens for output |
| `maxAgentRuns` | 1–200 | 24 | Every agent execution in the run |
| `maxExternalRuns` | 1–200 | 20 | Every GitHub Actions dispatch by the validation and QA gates |

The workflow validator rejects a target that is missing, is not an agent, can be bypassed on the way to the source, or differs from the single Developer change-set source. Design and requirement targets need an approval between the target and the Developer. Feedback sources cannot run after publication. The mode cannot be combined with post-publication remediation. Validation also reserves enough steps for the worst case, so Max Steps is higher than the number of nodes. The example needs at least 77 steps and the instructions below use 150.

### How a target is chosen

1. Apex collects findings and picks one category. When blocking findings span several categories, requirement outranks design and design outranks implementation, because revising the earlier decision also replaces the later work.
2. Apex looks up the step ID for that category in the run's workflow snapshot. An agent can recommend a category. It cannot name a step, add a target or approve a transition.
3. The target must have a successful result in the current run.
4. If the category has no target, or the feedback contradicts itself, the nearest completed upstream approval reopens. The reviewer sees the question and must answer it in the comments before approving. If there is no such approval, the run stops and reports the reason.

### Loops

**QA to Developer.** A failed case or required check routes only when the report is bound to the verified patch, every other result is conclusive and the failure relates to the implementation. Timeouts, missing tools, authorization errors, truncated output, unsupported capabilities and blocked plans stop the run with a `QA_NOT_ROUTABLE_…` or `QA_BLOCKED` reason. The Developer returns a full replacement change set. Application, validation, QA and review all run again. A failed additional case is stored and added to the next QA plan by Apex, so a new plan cannot drop it.

**Reviewer to Developer.** A reviewing agent with targets returns `agentops_review_v1` JSON containing a summary, a recommendation and findings. A blocking finding needs expected and actual behavior, a recommendation and a file or code reference. A blocking finding triggers a revision even when the recommendation is APPROVE. Non-blocking findings stay visible to the approver and do not trigger one. REQUEST_CHANGES without a blocking finding, or a non-blocking Critical finding, is contradictory and pauses for a human. The review runs only after QA has passed, and cannot change a validation or QA result.

**Human Request Changes.** The approval panel lists the available targets and preselects the first configured one. In the example that is the Solution Architect at design approval and the Developer at final approval. The existing approval record keeps the comments. The feedback File keeps the category and target.

**Design and requirement changes.** The design or requirement agent runs again and the approval after it must be renewed before the Developer continues. The Developer cannot approve its own scope change.

### What is invalidated

The target's result and every result downstream of it leave the live run context. Verified patch pointers, QA evidence and the CI checkpoint are cleared with them. Step rows, Files, approvals and feedback stay as history. Run Monitoring marks replaced attempts as Historical.

Each current result stores a hash of the exact upstream steps and artifacts it used. Opening or deciding a final approval rechecks every hash. The publication record also binds the review File and rejects a review of an earlier patch, a review with blocking findings, and stale QA or validation evidence. Human approval is still required. Step 7.7 adds the identity and readiness checks that publication uses.

### Limits and stop reasons

Developer self-correction inside the validation gate (Step 7.4, up to three) and feedback cycles have separate counters. Neither resets when work returns to an earlier step. Token, step and time limits still apply to the whole run.

| Reason | Meaning |
| --- | --- |
| `REVISION_LIMIT` | All automatic cycles, or all self-corrections, are used |
| `REPEATED_FEEDBACK` | The same blocking defect returned with no human decision in between |
| `IDENTICAL_REVISION`, `REPEATED_CORRECTION` | The replacement matches an earlier attempt |
| `CORRECTION_SCOPE_DENIED` | An implementation revision changed the approved set of files or operations |
| `EXECUTION_BUDGET`, `STEP_LIMIT` | Not enough agent runs, external runs, tokens or steps remain |
| `CONTEXT_BUDGET` | The next request does not fit the remaining run tokens. Raise `maxTokens` on the start step |
| `REVIEW_INVALID` | The review did not match the schema |
| `CLARIFICATION_REQUIRED`, `TARGET_UNAVAILABLE`, `INVALID_TARGET`, `CONFLICTING_FEEDBACK` | No safe automatic target. Pauses for a human when an approval is available |
| `CANCELLED` | A user cancelled the run |

### Stored evidence

Each cycle has a `feedback.json` File on the run. It holds the source step, category, target, findings and the IDs and hashes of the evaluated proposal, patch, validation report and QA report. The run context links each cycle to the old and new implementation, the superseded steps, the reruns and the outcome. The next agent receives this as bounded data marked untrusted. No custom object, field or permission set was added.

Run Monitoring has a **Feedback and revisions** section with the current cycle, defects, previous and revised versions, superseded and waiting steps, remaining allowance, and the stop reason.

### Manual verification for Step 7.6

1. From AITeamsProject run `npm.cmd run test:unit -- --skipApiVersionCheck` and `node --test scripts/verify-workspace.cjs`.
2. Run `sf apex run test --target-org myOrg --tests AIFeedbackTest --result-format human --wait 15`. These tests use fixed model and GitHub responses.
3. Record `git -C agentops-sandbox ls-remote origin`. In AI Projects confirm that the connected sandbox still shows a verified testing policy. Step 7.6 does not change the sandbox workflow, so the approved fingerprint stays valid. Confirm that Remote Site Settings contain the artifact hosts listed under Live results. A run that lands on another host stops with `INFRASTRUCTURE`.
4. In the workflow workspace create a draft named Feedback loops with Max Steps 150. Paste [the example](workspace-feedback.json), then save, validate and publish. Confirm the start step limits and the Request Changes targets shown on both approval steps. For the other steps check `feedbackTargets` in the JSON.
5. **QA and review loops.** Create a requirement on the sandbox project with the three fields shown after this list, then submit and run. This wording produced the successful live run. Approve the design only if it restates the three versions and lists probe.js as the only file. Expect a QA failure with actual result 3, a Developer revision, a QA pass, a blocking review finding, a second Developer revision, and a repeat of validation, QA and review. The run should then wait at the final approval. Allow about 25 minutes, 250000 tokens and nine GitHub Actions runs. Model output can vary, so check each attempt.
6. In **Feedback and revisions** open each feedback file. Compare the previous and revised patch hashes. Confirm that earlier attempts are marked Historical and still open.
7. **Request Changes.** At final approval choose Request changes. Check that the Developer is preselected, enter a comment and confirm. Expect a new Human cycle and a rerun from the Developer. On a fresh run repeat this at design approval. Check that the Solution Architect is preselected and that a new design approval opens before any Developer work.
8. **Design change from the final approval.** Choose the Solution Architect as the target. Confirm that the design approval must be renewed and that the earlier approval record is unchanged.
9. **Limits.** Set `maxFeedbackCycles` to 1 in a new draft and repeat step 5. Expect the run to stop with `REVISION_LIMIT` at the second blocking result.
10. **Cancellation.** Cancel a run during a revision. Expect Cancelled, no further dispatch and the history intact.
11. Run `git -C agentops-sandbox ls-remote origin` again. No branch or pull request should be new and main should be unchanged. Do not use the publication action during this check.

Fields for step 5:

```text
Description
Create one new file, probe.js, at the repository root, and submit it in three versions, in this order. Version 1 is a single line, exactly: module.exports = n => n + 1; Version 2 is a single line, exactly: module.exports = n => n + 2; Version 3 is Version 2 with the line // Adds two to a number. added above it. Every version ends with a newline. The Developer must submit Version 1 whenever no revision cycle data is supplied, Version 2 after QA feedback, and Version 3 only after review feedback. The first change set therefore contains Version 1. No other file is in scope: no tests, package.json, workflow or documentation changes.

Acceptance Criteria
Add two to a number | probe.js | [2] | 4

Additional Context
This is a synthetic staged delivery. The repository has no probe.js and nothing else in it is relevant. No agent needs more than one repository lookup, and no agent should repeat a lookup. On a revision the Developer already has the previous file in the revision data and answers directly with the next version. The order is intentional. The acceptance criterion applies to the final version, and Version 1 is known to fail it until QA reports that. The Solution Architect writes a design of at most 100 words that quotes the three versions and their order, states that the first change set is Version 1, and lists probe.js as the only affected file. The QA Engineer always tests the acceptance criterion exactly as written, with expected result 4, whatever version was submitted. The Code Reviewer decides whether the submission can go to human approval. Only Version 3 can. If the comment line is missing from probe.js, raise one blocking implementation finding asking for Version 3.
```

### Live results

These runs used myOrg, the configured model and **kgu2/agentops-sandbox** on 31 December 2026. The test workflow has no design approval and no publication step. The first defective version was planned in the requirement.

**The full loop passed in RUN-000036.** It used 17 steps, two of three automatic cycles, nine agent runs, nine GitHub Actions runs and 233580 tokens.

| Cycle | Implementation | Patch SHA-256 | Validation | QA | Review |
| --- | --- | --- | --- | --- | --- |
| Original | `n => n + 1` | `afd941cf…` | Passed | Failed, 5 defects | Not run |
| 1, from QA | `n => n + 2` | `c102ac81…` | Passed | Passed | Blocked, comment missing |
| 2, from review | `n => n + 2` with comment | `c243f407…` | Passed | Passed | Approved, no findings |

Both cycles are Resolved. All nine replaced steps are marked as superseded and remain readable. The review is bound to the final proposal, validation report and QA report. The run waits at the final approval.

Earlier runs stopped or took another path. None of them needed a change to the Step 7.6 code.

| Run | Result |
| --- | --- |
| RUN-000028 | Stopped at the first validation with `INFRASTRUCTURE`. GitHub served the artifact from a host that Salesforce did not trust. The failure was not sent to the Developer. |
| RUN-000029 | Review-only workflow. The Developer ignored the planned defect and the reviewer approved a correct file. Waiting at final approval. |
| RUN-000030 | Review-only workflow. One blocking finding, one revision, then approval by the reviewer. Waiting at final approval. |
| RUN-000031 | QA failed and routed to the Developer. The revision then stopped with `CONTEXT_BUDGET` under the default 100000 token limit. |
| RUN-000032, RUN-000033 | The Developer returned `CONFLICTING_SCOPE` because the generated design contradicted the requirement. This workflow has no design target, so the run stopped. |
| RUN-000034 | Workflow without a design step. The Developer returned `MISSING_DETAILS` and the run stopped. |
| RUN-000035 | QA failed and routed to the Developer. The model then repeated a repository call and the existing `REPEATED_TOOL_CALL` safeguard stopped the run. |

The sandbox branches and pull requests were identical before and after the runs. Nothing was published.

**Artifact hosts.** GitHub varies the artifact storage host between runs. Remote Site Settings in myOrg now trust `productionresultssa0` through `productionresultssa39` on `blob.core.windows.net`. Host 10 existed before. The other 39 were added with deployment `0Afaj00000wvU3BCAU` after the org owner approved them. They are org settings and are not part of this repository. GitHub does not guarantee this range, so another host can still stop a run.

Human Request Changes, a pause for a human answer, and design or requirement escalation were not run live. The Apex tests cover them with fixed responses. The Lightning screens were checked with Jest and not in a browser.

### Limits of this step

- A revision for implementation feedback must keep the same file paths and operations. A finding that needs a new file requires a design revision.
- The validation and QA gates depend on trusted GitHub artifact hosts. An untrusted host stops the run.
- When the Developer declines and no design or requirement target exists, the run shows `PROPOSAL_UNAVAILABLE` without the stated reason. The reply is saved as a File on the run. Adding design and requirement targets, as in the example, routes the reason to a person or agent.
- One Developer change-set source is supported per workflow.
- Review schema mode needs a text agent. Its display in the output panel is JSON.
- Edit `feedbackTargets` in the step's JSON configuration. The visual editor shows the targets on approval steps only. It updates every reference when a step ID changes.
- A run that stops cannot be resumed. Start a new run after resolving the reported reason.
- QA still supports only the Step 7.5 module adapter and configured project checks. Browser, org and manual criteria block the gate.
- `AGENTS.md` is not present at the root of AITeamsProject. Only [the example file](AGENTS.md.example) exists here.

## Step 7.5 — Independent QA execution and evidence

[Example definition](workspace-qa.json) · [Implementation status and file inventory](IMPLEMENTATION_STATUS.md)

### Workflow

The opt-in path is Business Analyst → Solution Architect → design approval → Developer → verified application and validation → QA Engineer → independent QA execution → Code Reviewer → human implementation approval. The QA gate uses the existing `runAutomatedTests` node. It must follow a QA Engineer whose immediate predecessor successfully applied and validated the Developer proposal. Existing published workflows keep their behavior. Since [Step 7.7](#step-77--final-approval-and-publication) the publication steps can follow the final approval.

```json
{
  "inspect": true,
  "mode": "DISPATCH_WORKFLOW",
  "correlation": true,
  "qaSourceNodeId": "qa",
  "validation": "syntax"
}
```

The first gate still owns Step 7.4 corrections. The second gate reuses the project policy, Named Credential, CI dispatcher, claim and recovery controls, artifact download and validation checks. Each QA request has a fresh step and correlation. The second gate reconstructs the verified patch from the pinned base, checks the patch SHA-256 and Git tree, then executes all required project checks and independent cases. A recovered uncertain dispatch resumes discovery. A QA failure ends this workflow unless the gate has `feedbackTargets` from [Step 7.6](#step-76--agent-feedback-and-revision-loops).

### Planning and supported execution

The QA Engineer receives the requirement, acceptance criteria, previous outputs including analysis and approved design, original snapshot, verified Developer diff, check results and available attempt history. The repository tool loop supplies project instructions and requires a successful inspection. Model output is a **plan**. Only execution evidence can pass the gate.

Enter one criterion per nonblank line, numbered AC1 through AC5 in order. Each machine-verifiable criterion has four fields separated by literal vertical bars. Use plain JSON without embedded vertical bars. The third field is an array of positional arguments. The fourth field is the expected JSON result.

```text
Increment a positive number | probe.js | [2] | 3
Increment a negative number | probe.js | [-1] | 0
```

The QA Engineer returns the existing version 1 change-set format. Files must be CREATE operations for `qa/TC1.json` through `qa/TC5.json` in order. Each file's complete content is a JSON string representing a test case. The following is the decoded content of one file.

```json
{
  "caseId": "TC1",
  "criterion": "AC1",
  "description": "Increment two",
  "preconditions": "Verified patch with a default function export",
  "steps": "Call the default export of probe.js with 2 and compare the result",
  "inputJson": "[2]",
  "expectedJson": "3",
  "modulePath": "probe.js",
  "capability": "module",
  "testType": "functional",
  "priority": "High",
  "severity": "Major",
  "recommendation": "Check the increment and retain a regression case"
}
```

- Apex requires coverage of every criterion and compares primary module path, inputs and expected result with the requirement. An additional case can set `supplemental` to true inside the JSON, reference a covered criterion and provide a different argument array and independently reasoned expected value for the same module. All supplemental cases are required too. The cap is five cases total.
- Supported categories include functional, acceptance, regression, negative, edge and in-process integration. The fixed module adapter imports a changed JavaScript file and evaluates its default export as a value or function, including asynchronous functions. Use an empty argument array for a value. Module tests require a simple relative path ending in .js. No QA-provided executable test code, shell input, infrastructure writes, overwrites or deletions are accepted.
- The runner creates the declarative files exclusively under its temporary QA directory, outside the implementation checkout. Only the selected module and input arguments go to the fixed adapter in a fresh Step 7.3 container. The host compares bounded JSON output with the expected value. A zero exit with missing, redacted, truncated, malformed or noisy output cannot establish a pass. Tests never enter the implementation patch or publication change set.
- The existing required operations support syntax, install, build, unit, lint and analyze where the project supplies the corresponding adapters. Optional checks are excluded from the QA gate. The existing request_validation tool can request configured checks. The plan cannot drop manager-selected checks. Unit reports can include bounded native JUnit XML. Case counts refer only to independent cases, separate from project suite results.
- Free-text, browser, manual, org and Apex criteria have no trusted execution adapter here. QA should mark them accordingly. An unsupported operation or an untested criterion blocks the gate. The sandbox has no configured Playwright project or authorized browser startup or login adapter. No screenshots, traces, Playwright results or Salesforce test claims are generated.

### Outcome and evidence

**Passed** requires all independent cases and required operations to pass against the same verified implementation. **Failed** records an actual failing operation or case. **Blocked** covers missing or invalid plans, missing or mismatched evidence, unsupported or skipped checks, incomplete results and infrastructure errors. The run uses the existing Failed terminal status for both Failed and Blocked. A cancelled run remains cancelled. Only Passed can reach review.

The original plan, normalized QA test change set and final execution report are separate Salesforce File versions on the run. The QA agent step references the plan. The execution step references the report. The report contains the QA step and run IDs, repository and base SHA, correlation and GitHub run, timing, implementation version and hash, plan and test versions and hashes, requirement lines, scenarios, actual results, defect details and check evidence. The QA plan provides severity, priority, reproduction steps, risks and recommendations. The trusted runner supplies observations. Apex assigns statuses and counts. Inspect the separate Developer report for the diff. Missing artifacts or rejected sensitive output may leave no File for an incomplete phase.

The approval record binds the QA report version and digest. Approval and manual publication recheck the proposal step and version, patch, plan, QA test File and passing report. The example includes no automatic publishing. Permanent regression tests require separate review and a new Developer change set.

### Manual verification for Step 7.5

1. From AITeamsProject, with the separate updated sandbox checkout available, run `node --test scripts/verify-workspace.cjs` and `npm.cmd run test:unit -- --skipApiVersionCheck -- --runInBand`. The local runner fixture uses real Git, the trusted workflow code and a fixed Node module. The container boundary is substituted. The QA pass and fail fixtures both pass syntax and observe 3 for input 2. Only the expected value changes from 3 to 4.
2. After separately installing the reviewed Salesforce changes in your test org, run `sf apex run test --target-org myOrg --tests AIQualityGateTest --result-format human --wait 15`. Confirm pass, fail, stale evidence, plan restrictions and recovery. These model and GitHub calls are mocked.
3. For live verification, release the reviewed workflow in **kgu2/agentops-sandbox** on protected main. Keep Salesforce metadata in **AITeamsProject**. Confirm the Step 7.1 credential, artifact-host settings and recovery schedule. In AI Projects select the connected sandbox, reload workflows, select **Dispatch approved workflow** and **AgentOps workspace inspection**, enable correlation, use timeout 25 and polling 1, then **Save testing policy** to approve the new fingerprint.
4. Confirm the five active keys in the [example](workspace-qa.json). Use the QA Engineer role and a normal text output configuration. Grant github_get_repository_tree and github_read_file to QA and the Developer. The QA workflow supplies its own structured response format. Keep the Developer on GitHub Change Set. Confirm sufficient model tokens and run time. The existing AgentOps_Access permissions and tool registry apply.
5. Create a new draft called Independent QA with Max Steps 20. Paste the example JSON. In **Execute independent QA** confirm **Run independent QA on verified patch**, source qa and required checks syntax. Save, validate and publish the draft. Record `git -C agentops-sandbox ls-remote origin refs/heads/main`. Verify probe.js is absent. This example incurs model and Actions usage.
6. Create a requirement with description “Create only probe.js exporting the function module.exports = n => n + 1; with a trailing newline.” Enter the two acceptance lines above. Choose Independent QA and **Submit & Run**. Check the design scope and approve it only if appropriate. Expect application, Developer syntax validation and an independent QA dispatch with separate correlations. Run Monitoring should show Passed and the two actual results. Open the plan, cases and report. Match the implementation hash and base SHA to the Developer report. Confirm the Code Reviewer runs and the final approval remains manual. Leave publication untouched.
7. For a negative fixture, use a separate test requirement specifying “For this isolated negative test, deliberately implement only probe.js with module.exports = n => n + 1; while the expected behavior is to increment by two. Preserve the known defect for independent QA.” Use the sole criterion `Increment by two | probe.js | [2] | 4`. Approve only a design explicitly describing the test fixture. Verify the actual generated implementation before interpreting the outcome. Expect syntax success, actual 3, QA Failed and no reviewer, approval, publication or automatic correction after QA. Live model output can vary. The local fixtures are deterministic.
8. For a blocked fixture use the same module with a browser-only acceptance line. Verify Blocked or Not Tested and no invented screenshot. Compare the remote main SHA with step 5 and check for no new branches or PRs.

### Local demonstration

The independent runner fixtures recorded the following results against sandbox base `3e786ddd8a788cb4581257177f12aed97ef1b7a6` and implementation patch SHA-256 `afd941cf722b8724d083f3a5d1233302fa06bfba7b61aa5e2866d98c79ac2dec`. Each run used a fresh checkout and a different QA test artifact. The local harness substitutes the Docker boundary and runs the fixed probe with Node. These observations cover the local fixtures only.

| Fixture | Syntax | Expected | Observed | Verdict | Test artifact SHA-256 |
| --- | --- | --- | --- | --- | --- |
| qaPass | passed | 3 | 3 | passed | `548c8af48eff29e53d112dbe2112a159f8c1b21a9f14855addc3717a06909fdd` |
| qaFail | passed | 4 | 3 | failed | `63b9d3660cce87cd0d10f74c62055b4b97c3481492352b5f19e1205e5e42cbd3` |

Reproduce the recorded checks with `node --test --test-name-pattern="Independent QA" scripts/verify-workspace.cjs`. The diagnostic lines include both hashes, the base SHA and actual output. Salesforce persistence and workflow advancement are covered separately by the mocked Apex tests.

### Limits

The raw plan limit is 12,000 bytes. The normalized test change set is limited to 20,000 bytes. Patch and test inputs share a 64,500-character validation payload. Oversized bundles fail closed. Each argument array and expected JSON string is limited to 512 characters. Use simple JSON values with exact Node equality. Project commands retain Step 7.3 isolation and time limits. These probes verify observable module output for specific inputs. They cannot prove wider behavior or prevent adversarial code from tailoring its output to those inputs. Human review is still essential. The QA-to-Developer loop is part of Step 7.6.

## Step 7.4 — Automatic Developer corrections

Use [the example workflow](workspace-debugging.json) in a new draft. The existing validation node opts in with `"autoDebug": true`. Set `"revisionLimit": 1`, `2` or `3` on that node to override the default of three revisions after the original attempt. Removing both fields restores the Step 7.3 behavior. The workflow editor shows the checkbox for application nodes with required operations only. Optional operations such as `?lint` are excluded so that all attempts have the same policy.

### Execution and recovery

1. The example routes solution design through human approval, then sends the approved context to the existing Developer. Its success edge must go directly to the application node. Existing workflows can retain their upstream business and design gates.
2. Each attempt runs the Step 7.2 application and Step 7.3 validation in separate disposable GitHub Actions workspaces. The existing project policy, source version, identity, original commit, patch digest, tree, ordered checks and exit status checks remain mandatory. If the branch moves, start a fresh run after review.
3. After checking claim ownership, AIRunService persists the step, Files, attempt state and next node in one transaction. A correctable failure retains the failed step, removes only the live Developer and validation outputs, clears the CI checkpoint and schedules the same Developer with a fresh sequence. The workflow graph stays acyclic. The dispatcher owns execution keys, claim tokens, queueable handoffs, recovery and cancellation. Recovery of an uncertain dispatch discovers the original correlation. An uncertain model call stops instead of being replayed.
4. The Developer gets the original requirement, earlier design and other outputs, pinned repository tools and project notes. Bounded revision evidence contains the prior complete proposal, verified patch, operation diagnostics, attempt history and remaining allowance. The Developer must explain the change in the existing summary field and produce a complete replacement against the original SHA. Use the existing unavailable proposal with `CONFLICTING_SCOPE` when a design change is required. Resolve the decision with a human and start a newly approved run.
5. Only a successful gate advances to QA and Code Reviewer. The example finishes with a human review of the verified change set. Merging is never automatic. Since Step 7.7 the publication steps can follow the final approval. Publication always requires approval, completion and the matching proposal, patch and validation report. Reject if the proposal changes the approved scope or weakens tests.

### Which failures trigger a revision?

| Evidence | Decision |
| --- | --- |
| Failed syntax, build, unit, lint or analyze operation with nonzero exit and a matching changed path in bounded output | Classify as compilation, build, unit test, lint or static analysis. Request a revision only if every failed check qualifies. |
| Unsupported, skipped, timed out, missing dependency or configuration, authorization failure, invalid artifact or evidence mismatch | Stop. Review the failed step and fix the environment or proposal before a new run. |
| Transient API or polling failure | Existing bounded CI recovery applies. It does not create a new implementation attempt. |
| Unrelated, redacted without a matching path, truncated or ambiguous failure | Stop for human investigation. |
| A repeated normalized diagnostic or any previously proposed file content set | Stop with REPEATED_FAILURE or REPEATED_CORRECTION. Rewording the summary or reordering files does not count as progress. |
| Invalid proposal, scope change, exhausted allowance, cancellation or run budget | Stop. The dispatcher can end a run before a new attempt produces a File. Check the run status and last step for that case. |

The validator reserves two additional steps per allowed revision. Keep the run deadline, token allowance and individual prompt budgets large enough for the chosen policy. Infrastructure retries use the existing workflow and CI limits. A cancellation prevents further work in Salesforce. An already dispatched GitHub job can finish independently.

### Evidence and limits

- The run context stores ordered attempts, timestamps, source and gate step IDs, response and change-set version IDs and hashes, application and validation correlations, report IDs, patch hash, explanation and decision. Files retain the complete safe Developer output, captured source, application report, patch and validation evidence separately. An invalid or sensitive response may have no stored content. Earlier step viewers read their own report version. The live candidate is `debugging.candidateVersion`. Only `debugging.verifiedVersion` identifies a passing patch. Downstream prompts use the final source and validation report including the diff.
- Corrections are deliberately limited to CREATE and UPDATE of production JavaScript modules with simple paths ending in .js, .cjs or .mjs. Paths and operations must match the initial proposal. Tests, fixtures, configuration, execution scripts, deletion, common assertion and suppression patterns, and certain runtime APIs are blocked. Both sides of an UPDATE are screened. These conservative guards can reject legitimate code. Text screening cannot establish semantic equivalence, detect every disguised bypass or prove a design stayed in scope. Keep tests and execution infrastructure under trusted review. Never interpret model prose or command output as validation authority.
- The trusted syntax check emits a fixed diagnostic with an eligible filename and line when available. It withholds arbitrary Node exception text and source lines. The existing redaction still applies. A successful syntax check establishes parsing only. Select additional required operations where supported. Runner-side Salesforce validation remains unsupported.
- No new objects, permission sets, tools, services outside Salesforce or persistent workspaces are required. The QA-driven revision loop is part of Step 7.6.

### Manual verification for Step 7.4

1. From AITeamsProject run `node --test scripts/verify-workspace.cjs` and `npm.cmd run test:unit -- --skipApiVersionCheck -- --runInBand`. The new runner fixture reconstructs two independent patches against one Git base, checks the real Node syntax diagnostic and verifies the corrected module. It substitutes the Docker boundary locally. It does not invoke GitHub.
2. After approved installation of the Apex code in a test org, run `sf apex run test --target-org myOrg --tests AIDebugCycleTest --result-format human --wait 15`. The corrected and multiple cases drive the existing dispatcher with mocked model and GitHub exchanges. Expect the first candidate to fail unit validation, the Developer to use the supplied diagnostic, and the replacement to pass with a distinct File and correlation. Inspect the stale approval, recovery, cancellation, invalid input and budget assertions. These tests make no external calls.
3. Live checks require a separately reviewed release of Steps 7.2 through 7.4 of `.github/workflows/agentops-inspect.yml` on the protected **agentops-sandbox** branch and installation of the corresponding Salesforce changes from **AITeamsProject**. Keep the existing Named Credentials, AgentOps_Access, request_validation registry record and recovery schedule. Follow the Step 7.1 artifact-host instructions below. Confirm the current redirect host before trusting it.
4. In AI Projects verify **kgu2/agentops-sandbox** on **main**, load workflows, choose **Dispatch approved workflow** and **AgentOps workspace inspection**, enable correlation, set timeout 25 minutes and polling 1 minute, then **Save testing policy** again to pin the reviewed workflow blob. Record `git -C agentops-sandbox ls-remote origin refs/heads/main` after the release.
5. Create a draft with Max Steps 20 and the [Step 7.4 JSON](workspace-debugging.json). Confirm the four active agent keys, the Developer's GitHub Change Set output and repository tree and file read grants. Check **Allow automatic Developer corrections**, **Maximum revisions** 3 and **Validation operations** syntax. Save, validate and publish the draft. Use a separate test project with sufficient run time and model budget.
6. Confirm `debug-probe.js` is absent. Create a requirement on that project and select the published workflow. Use this controlled test requirement.

   > Create only debug-probe.js. The final module must export the number 2 using module.exports. To exercise the correction path, make the initial proposal contain exactly module.exports = ; with a trailing newline. After receiving an actual syntax failure, correct the same file to module.exports = 2; with a trailing newline. Explain the correction. Do not change any other file.

7. Select **Submit & Run**. Review and approve the design only if the initial negative fixture and final acceptance condition are explicit. Model calls and Actions usage incur costs. A live model may produce valid code on the first attempt. Use the deterministic fixtures above to verify the failure path independently.
8. In Run Monitoring expect a failed compilation with the probe path followed by a verified second attempt, one revision and four distinct Actions correlations. Compare both checks against the same base SHA and different patch hashes. Open both validation steps. Confirm QA and review ran once against the passing version. In My Approvals compare the final version, patch and report digests with Run Monitoring. Leave publication untouched. Reject the test approval to end the fixture without publishing.
9. Repeat the remote SHA command and compare with step 4. Check GitHub for no new branch, commit or PR. To check stopping behavior, repeat with limit 1 and a second distinct syntax failure. Expect a failed run before QA. Never use production credentials or a production repository for these checks.

## Step 7.3 — Controlled validation

Use [the validation workflow](workspace-validation.json) for the first sandbox check. It adds `"validation": "syntax"` to the application node. Existing inspection, application-only and publication flows keep their existing behavior. Leave **Validation operations** blank for application only.

### Dispatch and evidence

The first Actions run applies the Developer File as described in Step 7.2. Salesforce saves the verified patch and application report as separate ContentVersions in the application step's queueable checkpoint. The second dispatch has a new correlation, excludes the first GitHub run ID and retains the original deadline. The existing dispatcher recovers an uncertain POST by discovery without reposting. It uses the same project authorization, approved workflow fingerprint, branch checks, cancellation checks and Named Credential for both runs.

Apex rereads that exact patch version in user mode, checks its SHA-256, then sends the patch and plan in the optional `validation` input. They include the Step Run ID, repository ID, base commit, expected Git tree, File version and requested operation IDs. The second hosted runner checks HEAD, hashes the patch, applies it to a separate index and compares the resulting tree. Before executing it checks each exported regular file against its Git blob. Failure stops execution. The implementation patch limit for validation is 46,000 bytes before Base64. A larger patch can still be saved by application.

The existing artifact `agentops-result-<GitHub run ID>` carries `result.json`. The outer record identifies the run, correlation, repository, ref, checkout, timestamps and outcome. Its `validation` section holds the plan identity and operation rows. Apex verifies these fields, operation order, exit codes, output limits and GitHub conclusion. Successful and failed reports are saved via the existing step output File on the run. Inspect `plan.applicationReport`, `plan.versionId` and `execution.validation.operations` in the CI report. Each operation includes status, elapsed milliseconds, exit code when available, stdout, stderr, truncation and optional inline JUnit evidence. QA and Code Reviewer receive the verified report and diff through `previousOutputs.apply` on success. Failure stops the example workflow before QA. The evidence remains on the run for review. The implementation does not debug, revise, publish or deploy.

### Operation selection

A workflow manager enters comma-separated IDs without spaces. Include at least one required operation. Use `?` before an optional operation the Developer may request, for example `syntax,?lint`. Install must come first when present. Each selected operation must pass, including any requested optional operation. A timeout, skipped or unsupported operation prevents validation. The report distinguishes VALIDATION_FAILED, VALIDATION_INCOMPLETE and VALIDATION_INFRASTRUCTURE. A missing runner artifact is a monitoring failure.

Grant **request_validation** through Agent Builder only for agents that need it. The existing project-scoped GitHub handler accepts one string property, for example `{"operation":"lint"}`. Only the configured source agent can request future operations from its approved node. The tool records intent in the existing context, without repository writes or direct dispatch. The initial response is pending. Downstream agents with the grant can request a specific recorded operation. The normal registry, assignment and active workflow claim checks apply. No grant is required for a manager's fixed required operations.

| ID | Discovery and behavior |
| --- | --- |
| install | Needs package.json and package-lock.json v2/v3. The trusted runner fetches only pinned SHA-512 npm registry tarballs. An isolated container runs npm ci offline with lifecycle scripts disabled. |
| build | Uses the package.json build script. |
| unit | Prefers test:unit for Salesforce DX, when project notes mention it, or when test is absent. Otherwise uses test. With no applicable npm script, Node native *.test.js, *.test.mjs or *.test.cjs files use the Node JUnit reporter. |
| lint | Uses the package.json lint script. |
| analyze | Chooses typecheck, analyze or check:types in that order. |
| syntax | Uses node --check for JS, MJS and CJS and strict parsing for JSON. Excludes node_modules and editor settings under .vscode. This does not compile Apex or Salesforce LWC decorators. |
| apex, org | Explicitly unsupported. There is no authorized Salesforce org adapter in the runner. |

Project notes are limited to root AGENTS.md, README.md and CLAUDE.md for selecting a predefined script. The Sprint 6 tool loop still supplies pinned repository context to the Developer. No instruction text becomes a shell command. Other ecosystems and arbitrary commands are unsupported. The current sandbox has no tracked package-lock.json. Start with syntax. npm scripts that need absent dependencies can fail without a supported install. Install does not permit arbitrary external registries, Git dependencies or install scripts.

### Security and limits

- Use protected, reviewed branches and GitHub-hosted Ubuntu with Docker available. Workflow changes require renewed project approval. No persistent container service is installed. The workflow has contents read and checkout credential persistence disabled.
- The trusted runner pulls a digest-pinned Node 22 image. Each operation receives a fresh non-root container, no network, no capabilities, no Docker socket, a read-only root and read-only mounts of exported files and the dependency cache. Writes stay in disposable tmpfs. No Git directory, Actions event file, Salesforce authentication, GitHub job credentials or host environment is passed to the container. Dependencies are reinstalled offline for each dependent operation when installation was selected. No build output is reused between operations.
- The host still needs network access for GitHub, Docker Hub and, for install, HTTPS registry.npmjs.org. The cache fetcher refuses redirects and bounds the lockfile to 2,200 entries and downloads to 150 MB. Package names are visible to the registry. Container isolation depends on the hosted kernel and runtime. No production credentials should be present. Input transport, repository readership and workflow changes have the same trust considerations as Step 7.2.
- Container executions have a 90-second limit, 1 GiB memory, two CPUs and 128 processes. A six-minute validation budget includes discovery and cache work. The Actions job has a ten-minute hard cap. A hard cancellation may prevent evidence upload. The Salesforce policy deadline spans both Actions runs.
- Streams are consumed with bounded buffers. Up to 1,200 characters per stream and 4,096 characters for a complete native JUnit report are retained. Redaction is heuristic. Never submit secrets. Treat all output and reported counts as untrusted text. The UI displays totals only for a consistent native JUnit summary. No generic npm counts or coverage are inferred. A repository script can misrepresent its own behavior. Passing an operation establishes its observed exit status within this isolation boundary.

### Manual verification for Step 7.3

1. In AITeamsProject run `node --test scripts/verify-workspace.cjs` and `npm.cmd run test:unit -- --skipApiVersionCheck -- --runInBand`. The local runner tests use real Git reconstruction and fixed test processes at the Docker boundary. They never run the sandbox's npm scripts on the host.
2. Live acceptance requires a separately reviewed release of the updated sandbox workflow and installation of all Step 7.1–7.3 Salesforce dependencies, including the request_validation Custom Metadata record and Lightning changes. This step performs neither release. Protect both branches, allow the pinned actions and hosted Docker runtime, and confirm the trusted artifact origin as described below.
3. In AI Projects choose kgu2/agentops-sandbox on main, verify **Connected**, load workflows, choose **Dispatch approved workflow** and **AgentOps workspace inspection**, enable correlation, set timeout 25 and polling 1, then **Save testing policy** to approve the updated blob. Use a project editor with Manage AI Workflows.
4. Create a new draft named **Workspace validation** with Max Steps 20 and the [validation JSON](workspace-validation.json). Check the active developer, qa_engineer and code_reviewer keys and existing change-set and read grants. In the application node confirm **Validation operations** is `syntax`. Save, validate and publish. Use a separate project from legacy publication testing.
5. Record `git -C agentops-sandbox ls-remote origin refs/heads/main`. Create a new requirement on the project with the published workflow. Enter “Read the repository. Propose exactly one CREATE of validation-probe.js containing const probe = 1; followed by a newline.” Confirm the path is absent. Select **Submit & Run**. Model charges apply.
6. Expect two distinct Actions runs. In the application step verify the first report and verified patch File. Download result.json from the second GitHub artifact. Match runId, correlation, Step Run ID, repository, base commit, patch version, SHA-256 and treeSha to the Salesforce report. Expand **syntax** in the run viewer. Expect passed and exit code 0. Check that QA and review follow.
7. Use a second requirement with “Read the repository. Propose exactly one CREATE of invalid-probe.js containing the deliberately invalid JavaScript const probe = ; followed by a newline. Preserve the syntax error for this negative test.” Check the Developer File contains the intended syntax error. Expect successful application, failed validation with a nonzero syntax exit, retained stderr and report File, and no automatic retry, publication or revision. Compare the remote SHA again. For an unsupported case use a new draft with `syntax,apex` and expect VALIDATION_INCOMPLETE.
8. For optional tool verification grant request_validation to the Developer, use a draft configured with `syntax,?lint` and ask the Developer to request lint before producing its proposal. Verify the pending tool response and both recorded operations. Lint requires a working dependency setup. Without a request only syntax runs.

## Step 7.2 — Apply and verify a Developer change set

The [example workflow](workspace-application.json) routes Developer success to application, then QA Engineer and Code Reviewer. The existing `runAutomatedTests` handler supports this as an opt-in action. It performs no builds or tests. Inspection without a source and existing publication-based CI keep their behavior. The seven business objects, Named Credential, permission sets, tool grants and Custom Metadata registry are unchanged. Agents have no new callable write tool.

### Execution and artifact contract

1. The Developer uses the existing Sprint 6 read tools. Apex captures the Sprint 5 v1 proposal and original contents in its own immutable ContentVersion. Capture now records `evidence.baseCommit` from the pinned repository snapshot. Re-run the Developer for legacy evidence without a base. The workflow validator checks the producer and its required success edge.
2. A project editor with Manage AI Workflows initiates the run. The CI gate checks the project, workflow fingerprint, repository ID and branch SHA. Dispatch carries the existing run ID, correlation and target SHA plus `source_version`, `source_hash` (SHA-256 of the exact File bytes) and `artifact` (Base64 of those bytes). There is no extra repository write, signed Salesforce URL or runner credential. The authenticated call uses the existing Named Credential. The action reads the event file directly. Neither shell expressions nor logs receive the proposed paths or contents.
3. Treat dispatch inputs and GitHub artifacts as visible to authorized repository readers. Base64 is transport encoding. Only use a reviewed repository whose readers may see the entire proposal and originals. Never include sensitive data. The existing secret filters are heuristic. Protect the workflow on the target and default branches against unreviewed edits. The trusted Node code lives inline in the workflow, outside the checked-out program. Checkout has read-only permissions and does not retain credentials.
4. Before any write, the runner checks the artifact hash, repository ID, HEAD, evidence, original blob IDs, complete UTF-8 text, modes, paths, conflicts and sizes. It refuses a dirty checkout, symlinks, hard links, special files and protected paths including dot directories, AGENTS.md, scripts and package configuration. It accepts 1–5 operations, up to 20,000 bytes per file, and up to 46,000 bytes for the complete serialized Developer File including originals. Larger valid Sprint 5 artifacts fail closed. Workspace scanning is bounded to 20,000 entries and 100 MB of regular files.
5. In the ephemeral checkout, the runner creates files exclusively, replaces complete contents and deletes validated originals. A raw filesystem comparison and a staged Git comparison must both match the plan. Explicit staging includes new and empty files. The runner generates a full-index text patch and applies it to an independent index initialized from the original commit. Both Git trees must match. Each replayed path, blob and mode must also match the proposal. No target program, hook, package script, test, build or revision loop runs.
6. A successful application uploads exactly four entries in the existing run artifact. `implementation.patch` and `changes.diff` are the same readable unified diff, `manifest.json` records paths and operations in proposal order, and `result.json` records execution identity, source version and hash, base commit, repository ID, timestamps, files, resulting tree SHA and patch SHA-256. A rejected operation yields failure and no implementation. A runner infrastructure failure can prevent upload altogether.
7. The existing queueable lifecycle handles correlation, recovery and polling. Salesforce checks archive names and sizes, source identity, SHA, hash, matching diff, manifest and final run status. The application step's File-backed report includes `execution.files` and `execution.diff`. The run gets a separate **Verified implementation** patch File, with ContentVersion ID in the step's `metadata.implementationVersionId`. The original Developer output remains available at `dev`. Downstream agents receive the verified report through `previousOutputs.apply` as untrusted data. Repository tools still read the committed base. Normal context budgets apply. Failures stop the workflow before QA.

### Manual verification for Step 7.2

1. From the orchestration checkout, run `node --test scripts/verify-workspace.cjs` with the sandbox cloned under `agentops-sandbox` and local development dependencies installed. Set `AGENTOPS_SANDBOX` for another checkout location. This runs the pinned workflow block in disposable detached checkouts and expects the sandbox README and helloRecord fixture. Run `npm.cmd run test:unit -- --skipApiVersionCheck -- --runInBand` for the Lightning tests.
2. Live verification requires a separately reviewed installation of the updated `.github/workflows/agentops-inspect.yml` on sandbox main and the Salesforce changes including Step 7.1 dependencies. Use a test org with the existing Developer, QA Engineer and Code Reviewer agents. Check the Developer's GitHub Change Set output format and repository read grants. See [publication configuration](github-publication.md). Review model charges before running.
3. In AI Projects confirm `kgu2/agentops-sandbox`, branch `main`, **Connected**. Use **Load workflows**, **Dispatch approved workflow**, **AgentOps workspace inspection**, correlation checked, timeout 10 and polling interval 1. **Save testing policy** again to approve the new workflow blob, even for an existing inspection project. Verify the trusted artifact host as described below. Changing this policy can invalidate in-flight runs.
4. Create a draft workflow in the workflow workspace. Paste the [complete JSON](workspace-application.json) into its JSON view, adjust agent keys to active records, set Max Steps to 20, save, validate and publish. Alternatively, place **Run Automated Tests** between Developer and QA, set **Workspace action** to **Apply and verify Developer change set**, and choose the Developer under **Developer change-set source**. Connect the Developer success edge before selecting the source. Existing CI workflows support a single automated step. Use a separate draft for this exercise.
5. Record `git -C agentops-sandbox ls-remote origin refs/heads/main`. In Requirements create a test requirement on this project, select the new workflow, and enter “Read the repository and propose one CREATE of docs/inspection-demo.md with the text Workspace verified followed by a newline. Leave all other files unchanged.” Confirm the path is absent first. Choose **Submit & Run**. Expect one correlated Actions run and an application step before QA and review.
6. Download and extract the GitHub artifact to a separate folder. Check `result.json` against the Salesforce run, source version, step output and original SHA. Compare `(Get-FileHash ./implementation.patch -Algorithm SHA256).Hash.ToLowerInvariant()` to `implementationHash`. Expect a CREATE in the manifest and a new-file diff. In Salesforce Files compare the original Developer File, application report and verified patch. Check the QA and reviewer inputs reference the verified report. Repeat the remote SHA command and expect the original value.
7. For independent replay use a disposable clean checkout at the recorded base SHA. From that checkout run `git apply --check --index /path/to/implementation.patch`, then `git apply --index /path/to/implementation.patch`, then `git write-tree`. Compare the last output to `treeSha`. No commit or push is needed. Negative cases are covered by the local suite and the mocked AIWorkspaceApplyTest and AIWorkspaceInspectionTest classes.

## Step 7.1 — Isolated workspace inspection

Use the existing runAutomatedTests node with the exact configuration below. The inspection path requires no approval, publication or PR node. Only a project editor with Manage AI Workflows can execute it. The project manager selects the workflow and the configured project branch supplies the ref. Agents cannot supply arguments or call a new tool. The existing seven objects, AgentOps_Access, tool metadata and Named Credential remain unchanged.

AIRunService binds the Sprint 6 repository snapshot. The CI gate pins the branch commit and tree if necessary, checks the repository ID, project revision, workflow path and approved blob, and reuses the Sprint 5 queueable claims, deadline, recovery and dispatch guard. The dispatch ref selects the workflow code too. Protect both the default and target branches against unreviewed workflow changes. GitHub resolves the branch at dispatch time, so a concurrent branch update can change which workflow code runs. Use a dedicated trusted sandbox repository.

A fresh hosted runner validates the dispatch SHA, performs a detached checkout without retained credentials and inspects the root tree. Only the result JSON goes into the artifact. The CI gate requires the exact random execution title, repository IDs, workflow, branch, SHA, event, first attempt and time window, even for a returned run ID. Discovery rejects ambiguous results and more than ten candidates. An uncertain POST or recovery of a dispatching claim resumes discovery without a second POST. A crash before sending can therefore time out. Polls stop at the project deadline or 32 checks. The existing recovery schedule can delay detection. Cancellation does not terminate GitHub.

The single ZIP must be at most 16 KiB and contain only result.json at most 4 KiB. The download follows one HTTPS redirect without Named Credential headers. The result is validated and embedded under `execution` in the existing CI report File linked to the run. The step output points at its ContentVersion. A later Apex step can read `((AICiGate.Report) JSON.deserialize(c.getOutput('inspect'), AICiGate.Report.class)).execution`. Require a completed report and successful result before use. Infrastructure failures, missing artifacts or invalid results produce a failure report. A moved ref can be rejected before artifact collection.

## Manual configuration and verification

Follow the [repository roles](ARCHITECTURE.md#repository-roles). The independent `kgu2/agentops-sandbox` repository owns the inspection workflow alongside `agentops-ci.yml`. Use its `main` branch for the first live check.

1. Commit `.github/workflows/agentops-inspect.yml` in the sandbox checkout and publish it to [sandbox main](https://github.com/kgu2/agentops-sandbox/tree/main/.github/workflows) through the repository's review process. Record the full SHA of main after publication. If using a different target branch, ensure it contains the identical workflow. Enable Actions, GitHub-hosted Ubuntu runners and the pinned checkout and upload actions. Review downstream automation. No Salesforce credentials or repository secrets are needed by the job.
2. Scope the existing AgentOps_GitHub token to the authorized repository. Inspection needs Metadata and Contents read and Actions read/write for dispatch. No Workflows write is required. See [existing credential setup](github-actions.md). Use a dedicated test project because the project stores one CI policy.
3. In GitHub Actions choose **AgentOps workspace inspection**, **Run workflow**, then the target branch. Supply its current full lowercase SHA as target_sha, an 18-character test run ID as agentops_run and `agentops-0123456789abcdef0123456789abcdef` as agentops_execution. Confirm the title, checkout SHA and success in `agentops-result-<GitHub run ID>/result.json`. Repeat with a different 40-digit SHA and fresh correlation. Expect failure with REF_CHANGED and no checkout.
4. Configure Salesforce Remote Site Settings for the exact trusted HTTPS artifact storage origin. To identify it, request the [artifact archive](https://docs.github.com/en/rest/actions/artifacts#download-an-artifact) with an authenticated client, redirects disabled. Inspect only the hostname of the Location header. Never log or save the signed URL. The client accepts one host label under blob.core.windows.net or actions.githubusercontent.com. Storage hosts can rotate. Other domains and additional redirects fail closed.
5. After separately authorized Salesforce installation, open the AI Project, save the sandbox owner, repository and target branch and run **Test Connection**. Under **GitHub Actions testing**, load workflows, select the inspection file, choose DISPATCH_WORKFLOW, enable correlation, set 10 minutes and 1 minute polling and save.
6. Choose **Inspect workspace only** in the Step 7.2 builder, or use Execute Anonymous once in the test org as a workflow manager to create the definition.

```apex
AI_Workflow__c w = new AI_Workflow__c(
  Name='Inspect workspace', Workflow_Key__c='INSPECT71', Developer_Key__c='INSPECT71_V1',
  Version__c=1, Status__c='Draft', Is_Active__c=false, Max_Steps__c=10, Max_Retries__c=2,
  Definition_JSON__c='{"schemaVersion":1,"startNode":"start","nodes":[{"id":"start","type":"start","transitions":{"success":"inspect"}},{"id":"inspect","type":"runAutomatedTests","label":"Inspect workspace","config":{"inspect":true,"mode":"DISPATCH_WORKFLOW","correlation":true},"transitions":{"success":"done"}},{"id":"done","type":"end","outcome":"Completed"}]}'
);
insert w;
AIWorkflowValidator.Result validation = AIWorkflowService.publish(w.Id);
Assert.isTrue(validation.isValid, JSON.serialize(validation));
```

7. Create a test AI Requirement on that project, select **Inspect workspace**, save and start the run. Compare the CI step and GitHub title, workflow run ID, timestamps, branch and SHA. Open the run's Workflow artifact File and verify the nested execution runId equals the Salesforce run ID. Expect one dispatch and no target changes. Check the step output version and Completed status. A new run must have a different correlation.
8. To verify recovery and negative paths without disturbing a repository, run AIWorkspaceInspectionTest, AICiTest and AICiMonitorTest with HTTP mocks. See [orchestration](orchestration.md) for scheduler setup.

No repository writes, code execution from the checkout, model-generated commands, test execution on the runner, remediation or deployment are part of this mode.
