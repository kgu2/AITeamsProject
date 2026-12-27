# AgentOps workflow definitions

Schema version 1 describes a directed acyclic graph. The [sample definition](../force-app/main/default/staticresources/AIWorkflowSample.resource) is both a deployable static resource and a test fixture.

| Property            | Contract                                                                                                                                                                         |
| ------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| schemaVersion       | Integer 1                                                                                                                                                                        |
| startNode           | Case-sensitive ID of the only start node                                                                                                                                         |
| nodes               | Array of node objects                                                                                                                                                            |
| nodes[].id          | Unique string, 1–100 characters without surrounding whitespace                                                                                                                   |
| nodes[].type        | start, agent, end, decision, approval, action or external_job                                                                                                                    |
| nodes[].label       | Required for approval nodes. Other nodes receive a warning if missing.                                                                                                                     |
| nodes[].config      | Required for approvals. See [gate configuration](approvals.md).                                                                                                                               |
| nodes[].agentKey    | Required on agents only. Use the exact key of an active, visible AI Agent.                                                                                                       |
| nodes[].transitions | Object mapping names to target IDs. Start requires success. Agents require success and failure. Decisions require match and otherwise. Approvals require approved. End nodes omit it or use an empty object. |
| nodes[].outcome     | Required on end nodes only. Use Completed or Failed.                                                                                                                             |

Start, agent, decision, approval and end are publishable. Use the [revision configuration](revisions.md) for a bounded review loop. See [orchestration](orchestration.md) for decision paths and budgets. Every node must be reachable from start and able to reach an end. The longest path including both endpoints must fit Max Steps (1–999999). Max Retries accepts 0–998. Validation checks active agent access, provider, system prompt, text-only configuration, absence of tools and schemas, and a minimum of 16 tokens for explicit output caps without executing nodes.

## Access and versions

AgentOps_Access provides draft access and controller access. Assign AgentOps_Workflow_Manager to authorized managers for publication, cloning and archival. Keep the permission off ordinary execution users. Managers need read and edit access to the affected family members and read access to the referenced agents. Private sharing remains in force.

Use a family key of up to 142 letters, digits or underscores and a developer key formed by appending _V and the positive version number. Version keys are unique ignoring case. Use a separate record per version. Publishing locks visible family rows, validates again, deactivates the previous active record and activates the draft in one transaction. The trigger maintains a unique active family value even across private sharing boundaries. If a lock or uniqueness conflict occurs, refresh the family and retry after checking access. A superseded version remains Published but inactive until archived. Published and archived records cannot be edited or deleted directly.

## Development org verification

Run the setup twice from the project root. It preserves an existing draft and skips a published or archived version.

```powershell
sf.cmd apex run -o agentops-dev -f scripts/apex/seedSampleWorkflow.apex
```

Check the AI Workflows tab for one SOFTWARE_DEVELOPMENT_V1 draft. Run this anonymous Apex as a manager to exercise the lifecycle without retaining changes. Use a fresh sample draft with no other versions in its family.

```apex
Savepoint sp = Database.setSavepoint();
try {
  AI_Workflow__c w = [SELECT Id FROM AI_Workflow__c WHERE Developer_Key__c='SOFTWARE_DEVELOPMENT_V1' WITH USER_MODE];
  Assert.isTrue(AIWorkflowService.publish(w.Id).isValid);
  Id nextId = AIWorkflowService.cloneDraft(w.Id);
  Assert.isTrue(AIWorkflowService.publish(nextId).isValid);
  Assert.areEqual(nextId, AIWorkflowService.latestActive('SOFTWARE_DEVELOPMENT').Id);
  AIWorkflowService.archive(w.Id);
} finally {
  Database.rollback(sp);
}
```

For a persisted published test version, try changing Definition JSON through the standard record page. Saving should fail. An ordinary user attempting publication through AIWorkflowController.publishWorkflow should receive a permission error. This publishing check performs no workflow execution or model calls.
