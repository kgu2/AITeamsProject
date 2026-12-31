# Step 5.6 · Controlled GitHub publication

## Scope and contract

Each Developer change-set attempt starts with mandatory repository inspection. The first model request requires a tool call. A successful tree, directory or file read against the pinned snapshot enables structured generation. Repository metadata alone does not count. A response without the required read stops with REPOSITORY_READ_REQUIRED. The provider schema requires 1–5 changes for a proposed file list. If the model cannot safely provide the full proposal, it can return null for files. Apex rejects that outcome as PROPOSAL_UNAVAILABLE before review. Empty arrays remain invalid. The monitor shows application-defined guidance without exposing rejected model text.

Only the workflow tool loop can create a publishable proposal. Set the role to Developer and choose GitHub Change Set in Output Format. Leave Output Schema empty and authorize github_read_file. The original Text marker `[AgentOps ChangeSet v1]` remains supported for legacy direct revision gates. The Responses adapter sends an application-owned strict JSON schema in text.format only for change-set generation. It rejects incomplete responses. See [Structured Outputs](https://developers.openai.com/api/docs/guides/structured-outputs/). Apex parses only final text, rejects duplicate keys and unexpected fields, and validates the full proposal against the pinned Git tree. No provider, tool registry or standalone Test Agent write operation exists.

Example proposal (replace each placeholder blob ID with the corresponding real original blob SHA). The strict format requires every field. CREATE sets originalSha to null and DELETE sets content to null. The server also accepts older artifacts omitting these inapplicable fields. An empty string means an intentionally empty UTF-8 file. Tests and limitations describe the proposal and do not trigger execution.

```json
{
  "schemaVersion": "1",
  "changeSetId": "docs-01",
  "summary": "Refresh the demo notes and retire obsolete instructions.",
  "commitMessage": "Refresh demo notes",
  "tests": "Review the rendered Markdown manually.",
  "limitations": "Documentation only.",
  "files": [
    {
      "operation": "CREATE",
      "path": "docs/new.md",
      "content": "New notes\n",
      "originalSha": null
    },
    {
      "operation": "UPDATE",
      "path": "docs/edit.md",
      "content": "Revised notes\n",
      "originalSha": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    },
    {
      "operation": "DELETE",
      "path": "docs/remove.md",
      "content": null,
      "originalSha": "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
    }
  ]
}
```

The model's changeSetId is a descriptive slug. Apex generates the security binding. AIChangeSet.capture stores the proposal plus trusted evidence (originals by path and GitHub repository ID) in one version of a Salesforce File on the run. The exact serialized bytes are hashed with SHA-256. AIApprovalNodeHandler binds the configured change-set source's step, version, digest, requirement, run, approval, project snapshot, feature name and repository identity in AI_Approval__c.Git_State__c. This internal field has no direct user grant. Lock_Closed_Attempt permits a checkpoint change after approval. AIGitBinding restricts checkpoint changes to the publication service and keeps closed decisions locked against ordinary edits. AIApprovalService seals the binding during the assigned human's decision transaction. Other workflow approvals carry no write capability. A revised proposal needs a fresh gate. A newer File version invalidates the old authorization even if the text is identical.

AIApprovalController.publication(approvalId) reads the protected state and retrieves the exact File in user mode. publishChanges(approvalId, cancel) accepts no file, repository, branch, base, approval outcome or limit inputs. The assigned reviewer must also be the decision maker with current project edit access. The run must have completed successfully with no cancellation or later approval gate. On Final Approval choose the upstream Developer under GitHub change-set source. Every path to the gate must include its success edge. The JSON setting is `config.changeSetSourceNodeId` and holds the workflow node ID. QA and Code Reviewer receive the proposal in previous outputs. To revise code from Final Approval, enable Allow Revisions and select Developer as the revision target. Request Changes delivers feedback and the previous proposal to Developer. QA and Code Reviewer then rerun in order. Only the new approval can authorize the replacement version. Reserve four steps per revision in addition to the original workflow and other approval budgets. Existing AgentOps Access grants controller access. Shared GitHub credentials make Salesforce authorization and minimization of project edit access essential.

## Publication and recovery

AIGitPublication.start locks the approval before scheduling one Queueable. Each phase checks the stored job ID and binding, loads the latest exact version, and checks project access and configuration. The worker performs callouts before acquiring the final lock to checkpoint and chain. A stale worker cannot replace a newer job's checkpoint. The existing GitHub client owns authentication, encoding, timeout, response size and sanitized errors. Its Git transport is enabled only during the worker's internal call. AIGitHubService provides typed repository, branch, tree and content reads.

1. **Preflight** rechecks the approval, saved identity, evidence, project access, repository ID, target commit and tree. It confirms that the feature branch does not exist and saves that fact before the first write.
2. **Branch** repeats the target checks and creates `refs/heads/agentops/{requirementId}/{runId}` at the pinned parent. Both identifiers are Salesforce IDs. The target and remote default are protected. After a lost response the branch is reused only when Preflight recorded it as absent and its head still equals the pinned parent. Any other existing ref requires inspection and a new run. Never take over or automatically delete that branch.
3. **Build** requires the feature head to remain at the parent. POST Base64 blobs, then a tree with base_tree and only the approved entries. A null SHA deletes a file. Each blob ID must equal the Git blob ID computed from the approved content. When the run has a validation report, the new tree must equal the tree that validation and QA tested. A difference stops before the commit. POST a single commit pointing to that tree with one explicit parent. Both author and committer use the same stored UTC timestamp and fixed AgentOps identity so a retried build can reproduce the same Git objects. Persist the tree and commit IDs before moving the ref.
4. **Publish** verifies the Git commit tree and parent, rereads the feature head and PATCHes the feature ref with force false. If a retry sees the expected commit, it proceeds directly to verification. Unexpected heads stop execution. A moved target requires regeneration and approval against a new snapshot.
5. **Verify** checks the remote head, commit, tree, parent and bounded compare (one ahead, with matching path, change type and content ID for every file). A deletion and creation that GitHub reports as a rename is accepted when both sides match. A commit URL can exist before publication. Only Verified confirms the comparison. Compare may fail after successful publication, for example when GitHub returns an oversized patch. Inspect GitHub before retrying. Retry verification leaves the ref untouched.

A `publication-result.json` File on the run records the outcome, identity, commit, tree and integrity checks. See [Step 7.7](sprint-7.md#step-77--final-approval-and-publication) for required evidence, drift and recovery.

The finalizer records interrupted jobs. After checking the remote state and resolving transient errors or waiting for rate limits, the same approver can select Publish or retry up to three times. No scheduled job is changed. Stop publication is terminal and cannot recall an in-flight request. Inspect the recorded phase and GitHub before taking further action. Salesforce and GitHub have no shared transaction. Target, default or feature refs and permissions can change between checks and a remote operation. Use repository rules and restrict other writers. No exactly-once guarantee, rollback, branch cleanup, force pushes, Actions integration, pull requests or merging. Existing repository automation may independently run on pushes. Use an isolated repository with automation disabled.

## Bounds and data handling

- One commit, one to five files, 20,000 UTF-8 bytes per original or proposal, 50,000 bytes each across originals and proposals, 65,000 bytes of model JSON, 125,000 bytes of serialized review evidence. Printable ASCII commit subject up to 120 characters. Base64 expands a 20,000-byte blob to 26,668 characters. Build uses at most ten requests. The existing client enforces 10-second timeouts, a 256 KiB response cap, heap, CPU and callout reserves. Full recursive tree must fit the existing 500-entry cap. The model read tool can return up to 20,000 characters, and less when several long files are read in one batch. Use small, fully visible inputs.
- Paths use ASCII letters, digits, underscores, periods and hyphens with slash separators. Each segment starts with a letter, digit or underscore. Limit 200 characters overall and 100 per segment. Hidden directories including .github, traversal, root paths, duplicates, parent conflicts, symlinks, executable files and submodules are excluded. Only regular 100644 text files with cls, trigger, js, ts, css, html, xml, json, md, txt, java, py, csv, yaml or yml extensions are supported.
- Credential paths, sensitive name fragments, common secret patterns, invalid UTF-8 in originals and binary controls are rejected. Filters can miss secrets or disguised binaries and can reject harmless source. Review every line. Use only repositories approved for external model disclosure. Repository text, revisions and File artifacts can be visible to Salesforce users with access. Do not copy credentials or source into logs. No generated source is executed by AgentOps.

## Configure the GitHub principal manually

Leave the existing read-only setup intact until the owner authorizes an isolated test repository. In GitHub open your avatar → Settings → Developer settings → Personal access tokens → Fine-grained tokens. Select the intended token, choose Edit, confirm the resource owner and expiration, and set Repository access to Only select repositories. Select only the authorized test repository. Under Repository permissions set Contents to Read and write, retain required Metadata read-only, leave all other permissions disabled and save. Complete any organization approval. If the shared token serves other repositories, avoid broadening its access. Use a dedicated authorized test token and coordinate any principal change.

If the token value changed, in Creative open Setup → Named Credentials → External Credentials → AgentOps GitHub External → Principals → GitHub_Principal → Edit. Update the existing Token authentication parameter with the raw value, without a Bearer prefix, and save. Keep the Named Credential and header settings unchanged. Never paste the token into Apex, an agent or chat. See [GitHub token management](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/managing-your-personal-access-tokens), [Git refs](https://docs.github.com/en/rest/git/refs), [Git trees](https://docs.github.com/en/rest/git/trees) and [connection checks](github-connectivity.md).

## Manual acceptance procedure

1. Obtain explicit authorization for a disposable test repository and the eventual change set. Exclude the AgentOps repository. Choose an existing target with small docs/edit.md, docs/remove.md and a control file. Record the target SHA, default SHA, control blob SHA and current branch list.
2. Open a dedicated AI Project, enable GitHub, save owner, repository and target, and test the connection. Require Connected. Confirm the reviewer has AgentOps Access, project edit rights, run and File visibility.
3. Configure the existing active Developer agent with GitHub Change Set output and github_read_file and github_get_repository_tree. This setting affects new runs of all workflows using that agent. Ask it to read complete inputs, keep the control untouched, and propose only the three documentation changes in the example. Allow enough output tokens.
4. Choose Create new version on your published workflow. Keep Developer → QA → Code Reviewer → Final Approval and the existing routes. Set GitHub change-set source on Final Approval to Developer. Validate, save and publish. Enable revisions targeting Developer on Final Approval to rerun the full review chain. Launch a new requirement on the test project. Use the workflow, not Test Agent.
5. At Waiting for Approval inspect the Developer tool trace and verify no branch or commit was created. A failed validation should show its error in the step trace and must not open a publishable gate.
6. Open the approval attempt in the run workspace. Check the summary, tests, limitations, repository, base, feature name, message, paths, operations and all side-by-side text. Compare the version ID and digest with the pinned artifact. Inspect the complete File if whitespace is unclear.
7. Confirm Publish or retry is absent. For an explicit server denial test while the gate is **pending**, use Execute Anonymous with the approval ID in the following guarded block. The row lock and pending assertion prevent a concurrent approval from turning this check into a publication.

```apex
Id key = 'REPLACE_WITH_PENDING_APPROVAL_ID';
AI_Approval__c gate = [SELECT Status__c FROM AI_Approval__c WHERE Id = :key FOR UPDATE];
Assert.areEqual('Pending', gate.Status__c);
Boolean denied = false;
try { AIApprovalController.publishChanges(key, false); }
catch (AuraHandledException expected) { denied = true; }
Assert.isTrue(denied);
```

8. Approve only the exact version after review. Wait for Completed. Verify approval alone left GitHub unchanged.
9. With explicit authorization for this repository and proposal, reopen the approval attempt and confirm Publish or retry. Use Refresh publication to observe Preflight, Branch, Build, Publish, Verify and Verified. Fast phases may finish between refreshes.
10. In GitHub find the exact feature ref and compare its head with the recorded target SHA.
11. Verify the added file, complete updated text and removed file match the reviewed operations.
12. Confirm one commit, one parent equal to the recorded target and the approved message.
13. Confirm the comparison lists only those paths and the control blob SHA is unchanged.
14. Verify both original target and default refs still point to their recorded SHAs.
15. Compare Salesforce's commit link, SHA, phase, error and retry count with GitHub.
16. Refresh the completed review. Verify publication is closed and no second commit appeared. The mock suite exercises duplicate jobs and timeout reconciliation.
17. On fresh runs reject one gate and request changes on another. Confirm rejection ends the run, a Developer revision creates a new version and reruns downstream reviewers before a new approval, and neither old gate can publish. Test replacement of the File or target movement only in the isolated fixture with appropriate authorization. Never run the generated code.
