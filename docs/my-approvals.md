# My Approvals and Salesforce notifications · Sprint 4.7

## Workspace and data

Open AgentOps → My Approvals. Pending opens first. History includes Approved, Rejected, Changes Requested and Cancelled. Search by approval number, run number, workflow name, step number or node key. Clear search and submit again to remove it. The badge always shows the total visible pending assignments for the signed-in user, even while searching history. The standard application tab has a static label. There is no project relationship to filter.

AIApprovalController.inbox delegates to AIApprovalService.inbox and returns AIApprovalPage. Queries use sharing, user mode, UserInfo.getUserId(), bound data values, allowlisted status and server-selected ordering. The service loads 25 lightweight rows and checks one extra for Next. Pending uses requested time and ID ascending. History uses last modified time and ID descending because resolved approvals are immutable and cancellations have no decision timestamp. Actual decision time is displayed when recorded. The page cursor uses the corresponding timestamp and ID. The list includes the step record number, node key, sequence and technical attempt. Revision ordinals appear in the full review and revised notification. No review context, requirement text, outputs, comments or artifacts are queried for the list.

Both the approval link and Salesforce notification target the Run_Monitoring tab through standard__navItemPage with c__runId and c__stepId. Run Monitoring prioritizes that exact step. AIApprovalController.linkedStep checks the run and gate in user mode for attempts outside the loaded timeline. The existing aiApprovalReview and AIApprovalController review and decision methods enforce attempt binding, access, status, assignment and file restrictions. An inaccessible link should show an error. The inbox offers no decision endpoint of its own.

Tab entry and Refresh reload the list. The AIApprovalChanged Lightning message channel signals a refresh after review submissions and waiting-step changes. No record data is broadcast. The workspace unsubscribes on disconnect. There is no new poll or scheduler. Across browser sessions use Refresh or reopen the tab.

## Dispatch and limitations

The AgentOps_Approval_Required custom notification type enables desktop and mobile. AIApprovalService queues AIApprovalNotification only after a successful new insert, sharing and read-back. An existing idempotency key or a duplicate-insert replay returns before scheduling. A new gate after revision has its own step and approval. Recovery of a waiting run does not enqueue another notification.

The existing AIWorkflowDispatcher.canChain checks queue capacity and stack depth. The waiting gate has no downstream job to enqueue. The notification job is committed with the transaction and executes separately after commit. A rollback discards the job. The worker checks that the record remains Pending, resolves the type by developer name and uses Messaging.CustomNotification with a single persisted reviewer ID. The title is AgentOps approval required. The body contains approval and run numbers and a positive revision number when applicable. It excludes instructions, comments, agent output and artifact data.

Unavailable queue capacity and catchable errors produce an ERROR debug log with the approval ID and a safe reason. These logs depend on Salesforce trace settings. There is no durable delivery receipt, automatic notification retry or exactly-once guarantee. A decision may race delivery. Open the approval to see its latest state. Existing pending records receive no retrospective notifications.

AgentOps_Access enables My Approvals and Send Custom Notifications. Existing controller and read permissions are reused. No change to protected approval writes, Workflow Manager privileges, object schema or record and Files sharing. A reviewer still needs access to the underlying records and files. The existing AgentOps application targets the Large form factor. Verify Lightning desktop first. Mobile delivery depends on enabled apps and device settings and does not guarantee mobile access to the workspace.

## Files under force-app/main/default

- New classes AIApprovalNotification and AIApprovalPage with class metadata.
- Updated classes AIApprovalService, AIApprovalController and AIWorkflowDispatcher. Updated AIApprovalServiceTest, AIApprovalIntegrationTest and AIRevisionTest.
- New lwc/aiMyApprovals bundle with JavaScript, template, CSS, metadata and __tests__/inbox.test.js.
- Updated lwc/aiRunWorkspace/aiRunWorkspace.js and __tests__/monitor.test.js.
- New tabs/My_Approvals.tab-meta.xml, messageChannels/AIApprovalChanged.messageChannel-meta.xml and notificationtypes/AgentOps_Approval_Required.notiftype-meta.xml.
- Updated applications/AgentOps.app-meta.xml and permissionsets/AgentOps_Access.permissionset-meta.xml.

## Deployment and tests

Creative only. Message channel 0Afaj00000wRijVCAS, main deployment 0Afaj00000wRk29CAC and final Run Monitoring cleanup 0Afaj00000wRklJCAS succeeded. The approved temporary scheduler pause was reversed and verified after every attempt. Final job 08eaj00001K2Sp1AAF was WAITING, hourly, America/New_York, owner 0054x000001xY61AAE. No business records were changed by deployment.

All 84 specified deployment tests and 72 Jest tests in eight suites passed. Deployment coverage was 50/59 lines for AIApprovalNotification, 473/538 for AIApprovalService, 128/148 for AIApprovalController and 244/290 for AIWorkflowDispatcher. ESLint, component formatting and Git whitespace checks passed. A read-only Apex check in Creative verified the two inbox queries, consistent count, page bounds and zero DML. The deployed notification type and Send Custom Notifications permission were verified directly. Mock dispatch tests do not verify Salesforce bell delivery. No live provider run, notification send or interactive Lightning walkthrough was performed.

## Creative manual verification

1. Confirm AgentOps_Access for the initiator and reviewer. As an administrator open Setup → Notification Builder → Custom Notifications. Check AgentOps Approval Required and its desktop and mobile channels. Under [Notification Delivery Settings](https://help.salesforce.com/s/articleView?id=notif_builder_delivery_settings.htm&language=en_US&type=5) enable the intended delivery channels and mobile app. Check app and device push permissions. Confirm the execution user has Send Custom Notifications. Use synthetic data. Live submissions and revisions can incur provider charges.
2. In Workflow Configuration select a published Business Analyst → Solution Architect → Solution Design Approval → Developer workflow or follow the [visual builder walkthrough](workflow-builder-approvals.md). Use Run Initiator, instructions “Review the technical design before development begins.”, Allow Revisions, target Solution Architect, limit 2, Maximum steps 12. Route each agent failure to Failed and Developer success to Completed. Validate, save and publish a new version if needed.
3. Open My Approvals and note the pending total. Under Requirements → New requirement request one library renewal unless another member has reserved the book. Require an audit trail and denial reason. Select the published workflow, Save Draft, Submit & Run and confirm. Record the run number.
4. At Waiting for Approval check the reviewer's Salesforce bell for one matching AgentOps approval required entry. Open it in Lightning desktop and verify the run number, gate, original design and revision 0 of 2. Open My Approvals, Refresh and check the total rose by one. Search by run and approval number. Check an unmatched search and clear it. If over 25 records, check Next and Previous. Open the approval number and compare the step with the notification destination.
5. Leave a test gate waiting through the next successful hourly AgentOps workflow reconciliation. Check Setup → Apex Jobs and Scheduled Jobs. Refresh the inbox and verify the same approval number with no second notification for that attempt. Do not reschedule the job.
6. Request Changes with “Explain transaction locking for simultaneous reservations and renewals.” Confirm. The original request leaves Pending and appears under Changes Requested and History. Once Architect finishes, expect one new approval number and one notification for revision 1. The count may already include the new request. Reopen the first history row and original notification. Check the original output and feedback remain read-only even while the new review is pending.
7. Open the revised notification or pending row. Verify revision 1 of 2, inspect the revised design and approve. Confirm the pending total returns to baseline, History contains both decisions and Developer proceeds to completion.
8. Submit a fresh requirement and cancel that waiting run using Run Monitoring → Cancel run. Refresh My Approvals. Verify removal from Pending, a Cancelled history row and a read-only old link.
9. For a second user, create a new workflow version. Set Specific User to a different active reviewer, save, validate and publish. Grant only appropriate workflow, requirement, run, step and file access through existing sharing. Use separate sessions. Initiate a fresh run as user A. Only B should receive the alert and find the item in My Approvals. A should not find it in Pending or History even if A can see the run. B should open the exact gate and decide. Check B's history and A's lack of decision controls. Cross-user continuation may wait for hourly reconciliation. Test an inaccessible step with a restricted account and expect an access error.
10. If the bell is empty, check the type, delivery channels, user settings, Apex Jobs for AIApprovalNotification and the executing user's debug logs. Use My Approvals to review the request without rerunning the workflow.

## Sprint 4.8 considerations

Confirm live desktop and mobile delivery behavior, review sharing prerequisites for different reviewers and decide whether operational requirements justify durable delivery diagnostics. No additional workflow features, reminder jobs or external communication channels were added.
