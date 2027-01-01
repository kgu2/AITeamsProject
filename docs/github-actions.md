# GitHub Actions testing in AgentOps

For [isolated execution](sprint-7.md), select **Inspect workspace only** or **Apply and verify Developer change set** on a Run Automated Tests node. Both use the approved sandbox inspection workflow. Only application sends the additional Developer File, version and hash. The publication-based CI instructions below apply to ordinary test workflows.

## Repository and token

Use a repository with an authorized, working test pipeline. AgentOps does not install or modify workflow files. Check all existing push and PR automation before approving changes. GitHub can run it even when AgentOps testing is disabled.

Use isolated runners, no production access, minimal GITHUB_TOKEN permissions and no deployment secrets. Avoid privileged pull_request_target and privileged follow-up workflows for untrusted code. Review runners, dependencies, reusable workflows, inputs and scripts before approving the pipeline. Filename and YAML checks are conservative heuristics. They cannot establish isolation or identify every deployment. See [GitHub secure use guidance](https://docs.github.com/en/actions/reference/security/secure-use).

1. Open [Fine-grained tokens](https://github.com/settings/personal-access-tokens). Choose **AgentOps Development**. Select **Edit** beside the resource owner.
2. Restrict access to the authorized sandbox. Under repository permissions add **Actions** with **Read-only** for monitoring. For explicitly approved dispatch use **Read and write** for Actions. See [GitHub workflow permissions](https://docs.github.com/en/rest/actions/workflows?apiVersion=2022-11-28).
3. Keep the existing Contents and Pull requests permissions for publication and PR creation and automatic Metadata read. Do not grant Workflows write. Save. Editing permissions on the same token does not require Salesforce credential replacement. Do not share the token.

## Project configuration

Use a project editor with the existing Manage AI Workflows custom permission. Save repository settings and use **Test Connection** before configuring testing. On the project under **GitHub Actions testing**, click **Load workflows**, choose an active reviewed pipeline and click **Save testing policy**. Default timeout is 30 minutes and polling interval is one minute. Timeout supports 1-30 minutes and polling 1-5 minutes up to the timeout. Do this before starting a run. Editing the project during a run can invalidate its snapshot.

The project controls one approved workflow for each purpose: **Pull request checks** and **Isolated workspace checks**. Choose the purpose under **Setting to change**. Saving or disabling one leaves the other unchanged, and a run uses the one that its test step needs. Isolated checks accept only the AgentOps inspection workflow with dispatch and correlation. Policies saved before Sprint 8 are still read. For Lightning components choose **Component checks** for pull requests, because AgentOps CI does not test components. The server resolves repository ID, workflow ID, path, name and default-branch workflow blob SHA. AI_Project__c.CI_Config__c is protected by the existing controller, project trigger and one-use write guard. Direct field access is unnecessary. **If the workflow file changes on GitHub, click Save testing policy again.** Until then every run stops at its tests with CI_WORKFLOW_CHANGED. Saving requires the current project revision. Repository configuration changes clear the policy.

| Mode                 | Behavior                                                                                                                                        |
| -------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------- |
| DISABLED             | Default without a saved policy. A workflow requesting CI cannot initialize. Other workflows are unaffected.                                     |
| MONITOR_EXISTING_RUN | Default editor selection. Without a PR source watch push on the published branch. With a PR source watch pull_request for that PR. No dispatch. |
| DISPATCH_WORKFLOW    | Send workflow_dispatch at the approved feature ref. Optional PR source adds PR verification.                                                    |

Dispatch requires a supported workflow_dispatch declaration. The only optional input is the generated agentops_execution identifier. Enable it on both project and action only if the existing workflow declares that input and includes it in run-name. Other required inputs, arbitrary strings, credentials and model-generated values are unsupported. The picker excludes inactive workflows and obvious deployment, release, production or publish names. The source check rejects common privileged patterns and may exclude legitimate workflows or uncommon YAML.

## Workflow Builder

Clone a draft version of **Full SDLC Approval Workflow (test)**. Reuse Business Analyst -> Solution Architect -> Design Approval -> Developer -> QA Engineer -> Code Reviewer -> Final Approval -> Publish Approved Changes -> Create Pull Request. Keep the Developer change-set binding and revision target, Run Initiator final approval, publication source and draft PR settings from [Step 5.7](github-pull-requests.md). The approving project editor must be the initiating and executing user.

Add **Run Automated Tests** with ID ci. Select Publish Approved Changes as its source. Choose the matching PR for pull_request CI. For push CI leave the PR source blank even if the step follows Create Pull Request. The workflow comes from the authorized project so a graph can serve multiple projects. Match the mode and optional correlation setting to the project. Leave timeout blank to inherit or choose a shorter duration. Connect PR success to ci. Connect ci success to Completed or another appropriate agent.

Failure stops by default. To analyze unsuccessful CI, enable the failure analysis checkbox. Connect failure to a text agent node and both outcomes of that agent to a Failed end. Reuse the QA agent under a distinct node ID. Ask it to summarize previousOutputs.ci, separate observations from hypotheses and suggest next steps. Analysis cannot turn the gate green. Infrastructure failures stop. Save, validate and publish. Allow sufficient maximum steps for all nodes and revisions.

## Authorization and service

AIWorkflowValidator and AICiConfig enforce upstream publication, a matching optional PR, compatible settings and one runAutomatedTests node. The action accepts sourceNodeId, optional pullNodeId, mode, optional minutes, correlation and analyzeFailure. Final Approval shows the workflow and warns when approval authorizes dispatch. The run snapshots the policy. AIGitAction and AIGitPublication recheck human approval, current attempt, project, verified publication File and hash. AICiGate checks the target and feature refs, repository, optional live PR and workflow identity. The workflow blob at the published SHA must match the approved one. Dispatch rechecks the default copy. Generated proposals cannot modify .github/workflows. Ref checks and dispatch are separate operations. An external ref change between calls is possible. Run matching and final checks block detected drift.

AICiApi provides typed workflows, workflow, dispatch, runs, getRun, jobs and artifacts operations over AIGitHubClient and the existing Named Credential. Catalog retrieval is bounded to three pages of 50. On API version 2022-11-28 the POST requests return_run_details and supports [200 with workflow_run_id and 204 without a body](https://docs.github.com/en/rest/actions/workflows?apiVersion=2022-11-28). Links are rebuilt from trusted repository identity and numeric IDs.

Discovery matches workflow ID, both repository IDs, event, exact branch, creation window, SHA and attempt. The window begins at publication, PR creation or dispatch preparation. Discovery filters by workflow, event, branch, time and non-PR head SHA. More than ten candidates, incomplete pages or multiple eligible matches stop execution. A returned ID still requires identity checks. Without an ID or correlation input one otherwise identical concurrent dispatch cannot be distinguished with certainty. Avoid competing dispatches.

For pull_request, verify one linked PR, its number, branches, repository IDs and head/base SHAs. The live PR must be open. Accept either the published head or the current [synthetic merge SHA](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows). Missing PR associations or unverifiable merge commits are rejected. The reported run SHA and PR merge context do not establish which files a workflow script actually checked out.

## Polling, recovery and cancellation

The existing Queueable persists AIExecutionContext.ci and rotates the claim token at handoff. Dispatch preparation is committed before a separate worker sends the request. After an empty success, ambiguous transport outcome or interrupted prepared worker, search for the corresponding run without sending another POST. A crash before POST can therefore cause a timeout with no external run. Inspect GitHub before starting a new approved execution. There is no exactly-once guarantee.

Workers release the transaction between polls. Monitoring is bounded to 32 polls, the configured timeout and the overall run deadline. All workflows request a chain depth of 1,000, because one agent that reads files can need more than 16 jobs and a repair more than 64. The existing finalizer and hourly sweep handle interruptions and chain exhaustion. Scheduling delays or a different recovery identity can prevent timely completion. Transient failures use up to three retries within the workflow budget, with rate-limit delay handling. Excessive delays stop safely. Salesforce cancellation stops progression. GitHub may continue. Refresh Test Status is read-only and cannot resume, dispatch or change a stored gate result.

## Result schema and limitations

A hashed Salesforce File records the original report for downstream use. The run checkpoint supports in-progress inspection. Schema version 1 includes the following fields.

- runId, stepId, publicationStep, approval, artifactVersion, owner, repo, repositoryId, workflowId, workflowName and workflowPath.
- mode, event, branch, target, parent, published, tested, mergeSha, prNumber, correlation, externalId, runNumber, attempt and url.
- phase, externalStatus, conclusion, kind, problem, polls, retries, since, checked, nextPoll, deadline, started, finished and durationSeconds.
- jobs with sanitized names, status, conclusion, URL and steps, failures, artifacts and a truncated indicator.

Only completed plus success passes. Queued, requested, waiting, pending and in_progress wait. Failure, cancellation, timeout, action required, skipped, neutral, stale, startup failure, missing or unknown conclusions never pass. A changed attempt is flagged without replacing history. Monitoring errors and timeouts are separate from unsuccessful GitHub conclusions. Duration uses run start and update timestamps. A green workflow provides no verified test count or coverage figure.

The response cap is 256 KiB. Diagnostics include up to 20 jobs, 15 steps per job and 20 artifact metadata entries. Jobs are scoped to the attempt. Artifact metadata is run-wide and may include earlier attempts. Oversized or inaccessible responses can stop collection. Use trusted run and job links for full detail. No log redirects, signed download links, ZIP extraction, screenshots, raw logs or individual test report parsing are used.

## Manual verification in Creative

1. Confirm authorization for the pipeline and change. Record the target SHA. Verify trigger filters, runner isolation and token scope. Load workflows and check the approved name and path.
2. Save the monitor policy and reopen the project. Configure the workflow as above. Reopen the draft and confirm source IDs, mode and timeout. Validate that a missing publication or mismatched PR is blocked.
3. Publish the test version. Submit a sandbox documentation requirement only if that path triggers CI. Confirm the design, Developer proposal, static QA and reviewer input versions. Verify the exact version, digest, destination and CI notice before Final Approval.
4. Approve only the authorized change. Check publication and draft PR, the reviewed commit and unchanged target SHA.
5. Inspect Run Automated Tests in Run Workspace. Compare the workflow, event, run number, ID, attempt, published SHA, GitHub run SHA and PR context with GitHub. Observe waiting between workers if CI is still running. Fast jobs can already be complete at discovery.
6. Select Refresh Test Status. Confirm no new GitHub run appears. Observe subsequent checkpoints, compare job and step conclusions, duration and artifact names, and inspect the result File and schemaVersion.
7. Confirm a passing run follows success. If using an analysis agent, verify its summary is separate from GitHub evidence. Failed CI must leave the branch, commit, approval and PR intact and cannot complete successfully.
8. For dispatch, first obtain explicit authorization for the pipeline and change. Configure both mode settings, verify the approval warning and confirm one feature-ref dispatch. Leave the PR unmerged. Use AICiTest and AICiMonitorTest for unsafe scenarios including lost responses, ambiguity, oversized results, drift, cancellations, rate limits and unsuccessful outcomes. Do not damage a shared repository to trigger failures.
9. Run a separate text-only workflow or an existing version without CI and verify no testing configuration is needed. Inspect an older completed execution for unchanged history.

[Step 5.9.1](remediation.md) adds a separate opt-in remediation policy with mandatory renewed approval. No automatic repair, merge, remote cancellation, new scheduler, permission set or test execution object is part of this step.
