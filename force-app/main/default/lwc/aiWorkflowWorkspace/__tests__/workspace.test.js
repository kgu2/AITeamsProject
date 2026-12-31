import { createElement } from "lwc";
import Workspace from "c/aiWorkflowWorkspace";
import Confirm from "lightning/confirm";
import Prompt from "lightning/prompt";
import workspace from "@salesforce/apex/AIWorkflowController.workspace";
import editor from "@salesforce/apex/AIWorkflowController.editor";
import saveDraft from "@salesforce/apex/AIWorkflowController.saveDraft";
import validateDefinition from "@salesforce/apex/AIWorkflowController.validateDefinition";
import publishReviewed from "@salesforce/apex/AIWorkflowController.publishReviewed";
jest.mock(
  "@salesforce/apex/AIWorkflowController.workspace",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIWorkflowController.editor",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIWorkflowController.saveDraft",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIWorkflowController.validateDefinition",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIWorkflowController.publishReviewed",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIWorkflowController.createDraftVersion",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIWorkflowController.archiveWorkflow",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
const flush = () =>
  new Promise((resolve) => require("timers").setImmediate(resolve));
const row = {
  Name: "First",
  Id: "one",
  Workflow_Key__c: "FIRST",
  Version__c: 1,
  Status__c: "Draft",
  Max_Steps__c: 20,
  Max_Retries__c: 2
};
const graph = {
  schemaVersion: 1,
  startNode: "s",
  nodes: [
    { id: "s", type: "start", transitions: { success: "end" } },
    { id: "end", type: "end", outcome: "Completed" }
  ]
};
let root;
const find = (selector) => root.querySelector(selector);
const button = (text) =>
  Array.from(root.querySelectorAll("button")).find(
    (b) => b.textContent.trim() === text
  );
const click = async (selector) => {
  find(selector).click();
  await flush();
};
const edit = async (el, value, event = "change") => {
  el.value = value;
  el.dispatchEvent(new CustomEvent(event));
  await flush();
};
const child = () => find("c-ai-workflow-node-editor").shadowRoot;
async function mount(status = "Draft", definition = graph, agents = []) {
  workspace.mockResolvedValue({
    workflows: [
      row,
      { ...row, Id: "two", Name: "Second" },
      { ...row, Id: "old", Name: "Historical", Status__c: "Archived" }
    ],
    agents,
    createable: true,
    manager: true
  });
  editor.mockResolvedValue({
    record: {
      ...row,
      Status__c: status,
      Definition_JSON__c: JSON.stringify(definition)
    },
    revision: "rev",
    editable: true
  });
  const element = createElement("c-ai-workflow-workspace", { is: Workspace });
  document.body.appendChild(element);
  root = element.shadowRoot;
  await flush();
  await click("[data-id=one]");
}
const field = (name) =>
  Array.from(
    child().querySelectorAll("input,select,lightning-input,lightning-textarea")
  ).find((el) => el.name === name) || null;
it("keeps the QA execution gate linked to its renamed planner", async () => {
  await mount(
    "Draft",
    {
      ...graph,
      nodes: [
        { ...graph.nodes[0], transitions: { success: "qa" } },
        {
          id: "qa",
          type: "agent",
          agentKey: "qa_engineer",
          label: "QA Engineer",
          transitions: { success: "gate", failure: "end" }
        },
        {
          id: "gate",
          type: "runAutomatedTests",
          config: { mode: "MONITOR_EXISTING_RUN" },
          transitions: { success: "end" }
        },
        graph.nodes[1]
      ]
    },
    [{ Agent_Key__c: "qa_engineer" }]
  );
  await click("[data-view=nodes]");
  await click('.split [data-index="2"]');
  await edit(field("workspaceAction"), "qa");
  await edit(field("qaSourceNodeId"), "qa");
  expect(field("validation").value).toBe("syntax");
  expect(field("autoDebug")).toBeNull();
  await click('.split [data-index="1"]');
  await edit(field("id"), "planner");
  await click("[data-view=json]");
  expect(JSON.parse(find(".code").value).nodes[2].config.qaSourceNodeId).toBe(
    "planner"
  );
});
it("configures verified application and preserves the source through a rename", async () => {
  await mount(
    "Draft",
    {
      ...graph,
      nodes: [
        { id: "s", type: "start", transitions: { success: "dev" } },
        {
          id: "dev",
          label: "Developer",
          agentKey: "developer",
          type: "agent",
          transitions: { success: "apply", failure: "end" }
        },
        {
          id: "apply",
          type: "runAutomatedTests",
          config: { mode: "MONITOR_EXISTING_RUN" },
          transitions: { success: "end" }
        },
        graph.nodes[1]
      ]
    },
    [{ Agent_Key__c: "developer", Output_Format__c: "GitHub Change Set" }]
  );
  await click("[data-view=nodes]");
  await click('.split [data-index="2"]');
  expect(field("workspaceAction").value).toBe("ci");
  await edit(field("workspaceAction"), "apply");
  expect(field("sourceNodeId")).toBeNull();
  await edit(field("changeSetSourceNodeId"), "dev");
  expect(field("validation").value).toBe("");
  await edit(field("validation"), "syntax,?lint");
  expect(field("autoDebug")).toBeNull();
  await edit(field("validation"), "syntax,unit");
  const debug = field("autoDebug");
  debug.checked = true;
  debug.dispatchEvent(new CustomEvent("change"));
  await flush();
  expect(field("revisionLimit").value).toBe("3");
  await edit(field("revisionLimit"), "2");
  await click('.split [data-index="1"]');
  await edit(field("id"), "producer");
  await click("[data-view=json]");
  expect(JSON.parse(find(".code").value).nodes[2].config).toEqual({
    inspect: true,
    mode: "DISPATCH_WORKFLOW",
    correlation: true,
    validation: "syntax,unit",
    autoDebug: true,
    revisionLimit: 2,
    changeSetSourceNodeId: "producer"
  });
});
const selectNode = async (index) =>
  click('.split [data-index="' + index + '"]');
const toggle = async (checked) => {
  const input = field("allowRevision");
  input.checked = checked;
  input.dispatchEvent(new CustomEvent("change"));
  await flush();
};
const design = {
  ...graph,
  nodes: [
    {
      ...graph.nodes[0],
      transitions: { success: "arch" },
      config: { maxTokens: 8000 }
    },
    graph.nodes[1],
    {
      id: "arch",
      type: "agent",
      label: "Architect",
      agentKey: "solution_architect",
      transitions: { success: "approval", failure: "failed" }
    },
    { id: "failed", type: "end", outcome: "Failed" }
  ]
};
it("configures and reopens an approval without changing agent settings", async () => {
  await mount("Draft", design);
  await click("[data-view=nodes]");
  await edit(find("[name=newType]"), "approval");
  button("Add node").click();
  await flush();
  expect(field("agentKey")).toBeNull();
  expect(field("assignment").value).toBe("runInitiator");
  expect(child().textContent).toContain("Enter review instructions");
  await edit(field("assignment"), "specificUser");
  const picker = child().querySelector("lightning-record-picker");
  expect(picker.objectApiName).toBe("User");
  expect(picker.filter.criteria[0]).toMatchObject({
    fieldPath: "IsActive",
    value: true
  });
  expect(child().textContent).toContain("Choose an active Salesforce user");
  const userId = "005000000000001AAA";
  picker.dispatchEvent(
    new CustomEvent("change", { detail: { recordId: userId } })
  );
  await flush();
  const instructions = "Check design.\nReview dependencies.";
  await edit(field("instructions"), instructions);
  await edit(field("approved"), "end");
  await toggle(true);
  expect(field("maxRevisions").value).toBe("3");
  expect(
    Array.from(field("revisionTargetNodeId").options, (o) => o.value)
  ).toEqual(["", "arch"]);
  await edit(field("revisionTargetNodeId"), "arch");
  await edit(field("changeSetSourceNodeId"), "arch");
  await edit(field("maxRevisions"), "11");
  expect(child().textContent).toContain("whole number");
  await edit(field("maxRevisions"), "2");
  expect(child().querySelector("[role=alert]")).toBeNull();
  await click("[data-view=json]");
  const saved = JSON.parse(find(".code").value);
  expect(saved.nodes.slice(0, 4)).toEqual(design.nodes);
  expect(saved.nodes[4]).toMatchObject({
    type: "approval",
    transitions: { approved: "end" },
    config: {
      assignment: "specificUser",
      userId,
      instructions,
      allowRevision: true,
      revisionTargetNodeId: "arch",
      maxRevisions: 2
    }
  });
  saveDraft.mockResolvedValueOnce("one");
  editor.mockResolvedValueOnce({
    record: { ...row, Definition_JSON__c: JSON.stringify(saved) },
    revision: "saved",
    editable: true
  });
  button("Save draft").click();
  await flush();
  expect(
    JSON.parse(saveDraft.mock.calls[0][0].draft.Definition_JSON__c)
  ).toEqual(saved);
  await click("[data-view=nodes]");
  await selectNode(4);
  expect(child().querySelector("lightning-record-picker").value).toBe(userId);
  expect(field("instructions").value).toBe(instructions);
  expect(field("revisionTargetNodeId").value).toBe("arch");
  await toggle(false);
  expect(field("maxRevisions")).toBeNull();
  expect(field("changeSetSourceNodeId").value).toBe("arch");
  await edit(field("changeSetSourceNodeId"), "");
  await edit(field("assignment"), "runInitiator");
  await click("[data-view=json]");
  expect(JSON.parse(find(".code").value).nodes[4].config).toEqual({
    assignment: "runInitiator",
    allowRevision: false,
    instructions
  });
});
it("offers Developer through QA and Code Review as revision targets", async () => {
  const agent = (id, success) => ({
    id,
    type: "agent",
    label: id,
    agentKey: id,
    transitions: { success, failure: "failed" }
  });
  await mount("Draft", {
    ...design,
    nodes: [
      ...design.nodes.slice(0, 2),
      agent("arch", "developer"),
      design.nodes[3],
      agent("developer", "qa"),
      agent("qa", "code_review"),
      agent("code_review", "approval"),
      {
        id: "approval",
        type: "approval",
        label: "Review",
        transitions: { approved: "end" },
        config: {
          assignment: "runInitiator",
          instructions: "Review",
          allowRevision: true,
          changeSetSourceNodeId: "developer"
        }
      }
    ]
  });
  await click("[data-view=nodes]");
  await selectNode(7);
  expect(
    Array.from(field("revisionTargetNodeId").options, (o) => o.value)
  ).toEqual(["", "arch", "developer", "qa", "code_review"]);
  await edit(field("revisionTargetNodeId"), "developer");
  await click("[data-view=json]");
  expect(JSON.parse(find(".code").value).nodes[7].config).toMatchObject({
    revisionTargetNodeId: "developer",
    changeSetSourceNodeId: "developer"
  });
});
it("locks the reviewer and revision controls on a published gate", async () => {
  await mount("Published", {
    ...design,
    nodes: [
      ...design.nodes,
      {
        id: "approval",
        type: "approval",
        label: "Review",
        transitions: { approved: "end" },
        config: {
          instructions: "Review",
          assignment: "specificUser",
          userId: "005000000000001AAA",
          allowRevision: true,
          revisionTargetNodeId: "arch"
        }
      }
    ]
  });
  await click("[data-view=nodes]");
  await selectNode(4);
  expect(child().querySelector("fieldset").disabled).toBe(true);
  expect(child().querySelector("lightning-record-picker").disabled).toBe(true);
  expect(field("allowRevision").disabled).toBe(true);
  expect(field("instructions").disabled).toBe(true);
});
it("remaps explicit IDs and flags broken revision routes without replacing a target", async () => {
  await mount("Draft", {
    ...design,
    nodes: [
      ...design.nodes,
      {
        id: "approval",
        type: "approval",
        label: "Review",
        transitions: { approved: "end" },
        config: {
          instructions: "Review",
          assignment: "runInitiator",
          allowRevision: true,
          revisionTargetNodeId: "arch"
        }
      }
    ]
  });
  await click("[data-view=nodes]");
  await selectNode(2);
  await edit(field("label"), "Renamed");
  await edit(field("id"), "design");
  await selectNode(4);
  expect(field("revisionTargetNodeId").value).toBe("design");
  expect(field("revisionTargetNodeId").textContent).toContain("Renamed");
  await selectNode(2);
  await edit(field("failure"), "end");
  await selectNode(4);
  expect(field("revisionTargetNodeId").value).toBe("design");
  expect(field("revisionTargetNodeId").textContent).toContain("Invalid target");
  expect(child().textContent).toContain("eligible revision target");
});
afterEach(() => {
  document.body.replaceChildren();
  jest.restoreAllMocks();
  jest.clearAllMocks();
});
it("selects a workflow, creates an agent and updates transitions and dependent IDs", async () => {
  await mount();
  expect(editor).toHaveBeenCalledWith({ workflowId: "one" });
  await click("[data-view=nodes]");
  await edit(find("[name=newType]"), "agent");
  button("Add node").click();
  await flush();
  await edit(child().querySelector("[name=label]"), "Review");
  await edit(child().querySelector("[name=success]"), "end");
  await click('.split [data-index="0"]');
  await edit(child().querySelector("[name=success]"), "agent");
  await click('.split [data-index="2"]');
  await edit(child().querySelector("[name=id]"), "review");
  await click("[data-view=json]");
  const parsed = JSON.parse(find(".code").value);
  expect(parsed.nodes[0].transitions.success).toBe("review");
  expect(parsed.nodes[2]).toMatchObject({
    label: "Review",
    id: "review",
    transitions: { success: "end" }
  });
});
it("preserves advanced properties and blocks malformed JSON without losing the graph", async () => {
  await mount();
  await click("[data-view=json]");
  const copy = JSON.parse(find(".code").value);
  copy.nodes[0].config = { maxTokens: 8000, extra: { label: "A" } };
  await edit(find(".code"), JSON.stringify(copy), "input");
  await click("[data-view=nodes]");
  expect(child().querySelector("[name=maxTokens]").value).toBe("8000");
  await click("[data-view=json]");
  await edit(find(".code"), "{", "input");
  await click("[data-view=settings]");
  expect(find("[role=alert]").textContent).toContain("JSON not applied");
  button("Save draft").click();
  await flush();
  expect(saveDraft).not.toHaveBeenCalled();
  jest.spyOn(Confirm, "open").mockResolvedValue(true);
  button("Revert edits").click();
  await flush();
  expect(JSON.parse(find(".code").value)).toEqual(copy);
});
it("renders server issues and navigates to a node", async () => {
  await mount();
  validateDefinition.mockResolvedValue({
    isValid: false,
    errors: [{ message: "Bad target", nodeId: "end" }],
    warnings: [{ message: "Missing label" }]
  });
  button("Validate").click();
  await flush();
  expect(find(".validation").textContent).toContain("Bad target");
  expect(find(".validation").textContent).toContain("Missing label");
  await click(".link");
  expect(child().querySelector("[name=id]").value).toBe("end");
});
it("keeps published versions read only with preview and version actions", async () => {
  await mount("Published");
  expect(find("fieldset").disabled).toBe(true);
  expect(button("Save draft")).toBeUndefined();
  await click("[data-view=json]");
  expect(find(".code").readOnly).toBe(true);
  await click("[data-view=preview]");
  expect(root.querySelectorAll(".routes li")).toHaveLength(2);
  expect(button("Create new version").disabled).toBe(false);
});
it("reserves the first of 999 attempt numbers for the original execution", async () => {
  await mount();
  const retries = find("[name=Max_Retries__c]");
  expect(retries.max).toBe("998");
  await edit(retries, "999");
  button("Save draft").click();
  await flush();
  expect(saveDraft).not.toHaveBeenCalled();
  expect(find("[role=alert]").textContent).toContain("998");
});

it("blocks switching and publishing unsaved changes and retains failed saves", async () => {
  await mount();
  jest.spyOn(Confirm, "open").mockResolvedValue(false);
  await edit(find("[name=Name]"), "Changed");
  await click("[data-id=two]");
  expect(editor).toHaveBeenCalledTimes(1);
  expect(button("Publish").disabled).toBe(true);
  saveDraft.mockRejectedValue({ body: { message: "Revision conflict" } });
  button("Save draft").click();
  await flush();
  expect(saveDraft).toHaveBeenCalledWith(
    expect.objectContaining({ expected: "rev" })
  );
  expect(find("[role=alert]").textContent).toContain("Revision conflict");
  expect(find("[name=Name]").value).toBe("Changed");
});
it("confirms publication and displays fresh server validation", async () => {
  await mount();
  jest
    .spyOn(Confirm, "open")
    .mockResolvedValueOnce(false)
    .mockResolvedValueOnce(true);
  publishReviewed.mockResolvedValue({
    isValid: false,
    errors: [{ message: "Agent inactive" }]
  });
  await click("[data-action=publish]");
  expect(publishReviewed).not.toHaveBeenCalled();
  await click("[data-action=publish]");
  expect(publishReviewed).toHaveBeenCalledWith({
    workflowId: "one",
    expected: "rev"
  });
  expect(find(".validation").textContent).toContain("Agent inactive");
});
it("blocks deleting a referenced target and updates decision output paths on rename", async () => {
  await mount();
  await click("[data-view=nodes]");
  await click('.split [data-index="1"]');
  button("Remove node").click();
  await flush();
  expect(find("[role=alert]").textContent).toContain("Update links");
  await edit(find("[name=newType]"), "decision");
  button("Add node").click();
  await flush();
  await edit(child().querySelector("[name=path]"), "outputs.s.outcome");
  await edit(child().querySelector("[name=operator]"), "exists");
  await click('.split [data-index="0"]');
  await edit(child().querySelector("[name=id]"), "entry");
  await click("[data-view=json]");
  const data = JSON.parse(find(".code").value);
  expect(data.startNode).toBe("entry");
  expect(data.nodes[2].config).toEqual({
    path: "outputs.entry.outcome",
    operator: "exists"
  });
});
it("retries invalid node configuration without dropping additional properties", async () => {
  await mount();
  await click("[data-view=nodes]");
  const prompt = jest
    .spyOn(Prompt, "open")
    .mockResolvedValueOnce("[")
    .mockResolvedValueOnce('{"maxTokens":9000,"nested":{"flag":true}}');
  child().querySelector("button").click();
  await flush();
  expect(prompt).toHaveBeenCalledTimes(2);
  await click("[data-view=json]");
  expect(JSON.parse(find(".code").value).nodes[0].config.nested.flag).toBe(
    true
  );
});
it("hides history by default and synchronizes the archived filter", async () => {
  await mount();
  const checkbox = '.filters input[type="checkbox"]';
  expect(find("[data-id=old]")).toBeNull();
  await click(checkbox);
  expect(find("[data-id=old]")).toBeTruthy();
  await click(checkbox);
  await edit(find(".filters select"), "Archived");
  expect(find(checkbox).checked).toBe(true);
  expect(find("[data-id=one]")).toBeNull();
  await click(checkbox);
  expect(find("[data-id=old]")).toBeNull();
  expect(find("[data-id=one]")).toBeTruthy();
});
it("filters list and handles a failed refresh", async () => {
  await mount();
  await edit(find("input[type=search]"), "second", "input");
  expect(root.querySelectorAll(".list button")).toHaveLength(1);
  await edit(find(".filters select"), "Archived");
  expect(root.querySelectorAll(".list button")).toHaveLength(0);
  workspace.mockRejectedValueOnce({ body: { message: "Refresh failed" } });
  await click("lightning-button-icon");
  expect(find("[role=alert]").textContent).toContain("Refresh failed");
});

it("filters source formats independently from revision targets", async () => {
  const nodes = [
    ...design.nodes,
    {
      id: "approval",
      type: "approval",
      label: "Final",
      config: {
        assignment: "runInitiator",
        instructions: "Review",
        allowRevision: true
      },
      transitions: { approved: "end" }
    }
  ];
  await mount("Draft", { ...design, nodes }, [
    { Agent_Key__c: "solution_architect", Output_Format__c: "Text" }
  ]);
  await click("[data-view=nodes]");
  await selectNode(4);
  expect(
    Array.from(field("changeSetSourceNodeId").options, (o) => o.value)
  ).toEqual([""]);
  expect(
    Array.from(field("revisionTargetNodeId").options, (o) => o.value)
  ).toContain("arch");
});
