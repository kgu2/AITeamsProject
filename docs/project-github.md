# AI Projects and GitHub (Step 5.3)

In AgentOps → AI Projects, open an existing record or select New and enter a project name. The seventh AgentOps object, `AI_Project__c`, starts empty and has private sharing. Creative's other `Project__c` remains independent. No project link is required on existing workflows. The desktop Lightning record page places the configuration beside standard record details.

## Fields and lifecycle

- GitHub_Enabled__c defaults false. GitHub_Owner__c and GitHub_Repository__c are optional Text(100) unless enabled. GitHub_Repository_URL__c is a text formula built from valid owner and repository names with a fixed https://github.com/ prefix.
- GitHub_Target_Branch__c is optional Text(255). A blank target follows the verified GitHub_Default_Branch__c (Text 255). Preserve explicit targets on refresh.
- GitHub_Connection_Status__c is a picklist with Not Configured, Not Verified, Connected and Failed. GitHub_Last_Connection_Check__c is Date/Time. Restrict editing of status, timestamp and default branch to trusted verification logic.
- Validate identifiers and branch syntax and invalidate verification on configuration changes in a before trigger, including standard edits. Disabled projects cannot resolve executable GitHub context.
- Enforce sharing, CRUD and FLS. Accept only editable settings from the client. Test saved configuration in a separate transaction via AIGitHubService.getRepository and getBranch. Re-read under lock after callouts and reject stale results before writing status. Resolve future context by project ID with enabled and verification checks. Access can change after verification.

## Security and controller contract

AgentOps_Access grants create, read and edit, with no delete, view-all or modify-all grant. The only new Apex class grant is AIProjectGitHubController. The service uses sharing, user-mode reads and configuration DML, field checks and UserRecordAccess. Verification updates only the three managed fields in system mode after checking edit rights. AIProject.trigger ignores other writes to these values, including values supplied at creation. The repository link is a formula.

- `load(recordId)` returns settings, edit capability, status, last check and a revision computed from configuration, verification state and SystemModstamp.
- `save(recordId, expected, enabled, owner, repo, target)` locks and compares the saved revision. A changed owner, repository, target (case-sensitive) or toggle clears default and check time. Disabled means Not Configured. Enabled changes mean Not Verified. Save and verify are separate requests.
- `verify(recordId, expected)` performs at most two GETs, then locks and compares again. Success stores Connected, the actual default and check time. Failure stores Failed and check time, clears the verified default and returns a safe error. Explicit target is preserved. Reload after a conflict.
- `branches(recordId, expected)` requests up to three pages of 100 names. Choose a returned branch or enter a name manually. Refreshing choices does not change verification.
- `AIProjectGitHubService.resolve(Id recordId)` returns a Context with owner, repo and effective branch for an accessible, enabled, Connected project. It throws InvalidRequestException for disabled or unverified configurations. Resolve again before future operations and handle current GitHub errors. A successful historical check does not guarantee access.

All GitHub calls use the shared [Named Credential](github-connectivity.md) and [read service](github-service.md). Editors can test repositories accessible to that principal. Scope the token to approved repositories with Contents read-only. No secrets, GitHub writes, agent tools or automatic retries are added. Other browser sessions require a reload to see changes.

## Manual acceptance after deployment

1. Open an authorized project and enable GitHub. Enter kgu2 and AITeamsProject, leave target blank and save. Expect Not Verified.
2. Test Connection. Confirm Connected, actual default branch and updated check time. Open the displayed GitHub URL.
3. Refresh branches, choose a target, save and retest. Confirm the explicit target survives refresh. Test manual entry of a missing branch and confirm failure.
4. Change the repository through standard record edit. Confirm previous verification is cleared. Reject an invalid URL. Save a syntactically valid nonexistent name and confirm Test Connection reports failure.
5. Restore the original repository, clear target, save and retest. Disable GitHub, save and confirm project edits still work while testing and branch retrieval are blocked.
6. Check a read-only user and a user without record access. In two sessions change the target during verification and confirm the older result cannot overwrite the new configuration.
