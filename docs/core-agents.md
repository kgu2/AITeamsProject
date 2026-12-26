# Core AI agents

These are independent, editable AI_Agent__c records. The [insert-only seed script](../scripts/apex/seedCoreAgents.apex) contains the complete system prompts and templates. Running a deployment alone does not create records.

## Install or add missing agents

From the project root, confirm the alias points to the intended Developer Edition org. The current development org is Creative, ID `00D4x000004zpcrEAA`. Use a user with AgentOps_Access and visibility into any existing core records.

```powershell
sf data query --target-org agentops-dev --query "SELECT Id, Name, OrganizationType FROM Organization"
sf apex run --target-org agentops-dev --file scripts/apex/seedCoreAgents.apex
```

Check the final `Core agent totals` line, including the failed count even when Apex completes. The script queries keys and inserts missing rows in user mode. It never updates, deletes or calls the provider. Successful inserts can commit alongside failures. Resolve reported access or validation errors and rerun. A private record hidden from the installer can cause a duplicate-key failure. Check with the owner before taking action. The script logs only keys, counts and error codes. Avoid sharing full CLI transcripts or verbose Salesforce debug logs, which can include script source.

## Settings and use

All five start active with OpenAI, Text output, blank Model, empty schema and empty tool configuration. No sampling controls are configured. The deployed AgentExecutionService resolves a blank model to `gpt-6-luna`. Explicit token budgets below override its 2,000-token fallback. The [model limit](https://developers.openai.com/api/docs/models/gpt-6-luna) is 128,000 output tokens. The Playground's 8,192-token UI ceiling applies only to Playground requests. Recheck budgets if the inherited model changes.

In AgentOps → Agent Builder, select an agent, edit its configuration and save. Keep its stable key. To maintain a variant, clone it, supply a different key, review the inactive draft and activate when ready. Reruns preserve edits and inactive status. To adopt later seed changes for existing records, compare and apply them manually. Shares determine who can see each record.

Use Test Agent on a saved active record. Each double-braced name below is a required case-sensitive textarea. Use explicit statements such as “No test evidence supplied” when evidence is absent. Preview Prompt resolves the saved template without a callout. Execute Agent sends the inputs and saved instructions to OpenAI and can incur charges. Use nonsensitive inputs. An incomplete result requires review of the input, output limit and provider error. A larger budget does not guarantee completion.

## Templates and possible future input mapping

These mappings describe manual inputs today. Review each output before using it downstream. There are no automated handoffs or approval gates.

### Business Analyst

`business_analyst` · 8,192 max output tokens

Turns business requests into testable requirements and flags questions for stakeholders. Supply the original request and known project constraints.

```text
Business request:
{{requirement}}

Project context:
{{projectContext}}

Analyze the request and produce detailed business requirements and testable acceptance criteria.
```

### Solution Architect

`solution_architect` · 16,384 max output tokens

Designs a solution and implementation plan from approved requirements and project constraints. Use reviewed Business Analyst output for businessRequirements. Supply the applicable project context separately.

```text
Approved business requirements:
{{businessRequirements}}

Project context:
{{projectContext}}

Produce a detailed technical solution and implementation plan.
```

### Developer

`developer` · 32,768 max output tokens

Proposes source changes and unit tests from the approved design and supplied repository context. Use reviewed Business Analyst and Solution Architect outputs for businessRequirements and technicalDesign. Supply projectContext and relevant repository excerpts as repositoryContext.

```text
Business requirements:
{{businessRequirements}}

Approved technical design:
{{technicalDesign}}

Project context:
{{projectContext}}

Repository context:
{{repositoryContext}}

Produce the implementation and associated unit tests.
```

### QA Engineer

`qa_engineer` · 16,384 max output tokens

Assesses acceptance criteria, regression risks and supplied test evidence. Use the reviewed requirements and design, the actual implementation or a clearly labeled proposal, and independently collected testResults.

```text
Business requirements:
{{businessRequirements}}

Technical design:
{{technicalDesign}}

Implementation:
{{implementation}}

Test execution evidence:
{{testResults}}

Evaluate the implementation and produce a QA assessment.
```

### Code Reviewer

`code_reviewer` · 8,192 max output tokens

Reviews supplied changes and QA findings and recommends approval or corrections for human review. Reuse the requirements, design, implementation and project context. Supply the QA Engineer assessment as qaResults. The recommendation requires human review.

```text
Business requirements:
{{businessRequirements}}

Technical design:
{{technicalDesign}}

Implementation:
{{implementation}}

QA assessment:
{{qaResults}}

Project context:
{{projectContext}}

Perform an independent code review and provide a final recommendation.
```

## Execution boundaries

Responses are plain text. Agents cannot inspect or modify a repository, execute tests, deploy code, enforce schemas, invoke tools or persist run history. Supply actual source and test evidence manually. Treat proposed code, test cases and review recommendations as advisory.
