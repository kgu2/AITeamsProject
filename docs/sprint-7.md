# Sprint 7 — Step 7.1 isolated workspace inspection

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
6. Use Execute Anonymous once in the test org as a workflow manager to create the definition. This mode has no dedicated builder control. Avoid resaving it through the visual editor.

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
