import { createElement } from "lwc";
import AgentBuilder from "c/agentBuilder";
import list from "@salesforce/apex/AgentBuilderController.listAgents";
import tools from "@salesforce/apex/AgentBuilderController.listTools";
jest.mock(
  "@salesforce/apex/AgentBuilderController.listTools",
  () => ({
    default:
      require("@salesforce/wire-service-jest-util").createApexTestWireAdapter(
        jest.fn()
      )
  }),
  { virtual: true }
);
import { refreshApex } from "@salesforce/apex";
import { getRecord, createRecord, updateRecord } from "lightning/uiRecordApi";
import {
  getObjectInfo,
  getPicklistValuesByRecordType as picks
} from "lightning/uiObjectInfoApi";
import Confirm from "lightning/confirm";
jest.mock(
  "@salesforce/apex/AgentBuilderController.listAgents",
  () => ({
    default:
      require("@salesforce/wire-service-jest-util").createApexTestWireAdapter(
        jest.fn()
      )
  }),
  { virtual: true }
);
jest.mock("@salesforce/apex", () => ({ refreshApex: jest.fn() }), {
  virtual: true
});
const flush = () =>
  new Promise((resolve) => require("timers").setImmediate(resolve));
const record = {
  Tool_Configuration__c: null,
  Name: "Alpha",
  Agent_Key__c: "alpha",
  Is_Active__c: true,
  Agent_Role__c: "Developer",
  System_Prompt__c: "Instructions",
  User_Prompt_Template__c: "{{item}}",
  Max_Output_Tokens__c: 500
};
const row = {
  Id: "a01",
  Name: "Alpha",
  Is_Active__c: true,
  Agent_Role__c: "Developer"
};
let root;
const field = (name) => root.querySelector('[data-field="' + name + '"]');
const button = (label) =>
  [...root.querySelectorAll("lightning-button")].find((b) => b.label === label);
function change(name, value) {
  const input = field(name);
  input.value = value;
  input.dispatchEvent(new CustomEvent("change"));
}
async function select() {
  root.querySelector("button").click();
  await flush();
  getRecord.emit({
    id: row.Id,
    fields: Object.fromEntries(
      Object.entries({ ...record, LastModifiedDate: "version1" }).map(
        ([key, value]) => [key, { value }]
      )
    )
  });
  await flush();
}
beforeEach(async () => {
  const el = createElement("c-agent-builder", { is: AgentBuilder });
  document.body.appendChild(el);
  root = el.shadowRoot;
  await flush();
  const fields = {};
  Object.keys(record).forEach((name) => {
    fields[name] = {
      createable: true,
      updateable: true,
      label: name,
      dataType: name.includes("Prompt")
        ? "TextArea"
        : name === "Agent_Role__c"
          ? "Picklist"
          : "String"
    };
  });
  getObjectInfo.emit({
    defaultRecordTypeId: "default",
    fields,
    createable: true,
    updateable: true
  });
  await flush();
  picks.emit({
    picklistFieldValues: {
      Agent_Role__c: { values: [{ label: "Developer", value: "Developer" }] }
    }
  });
  list.emit([row]);
  await flush();
});
afterEach(() => {
  while (document.body.firstChild)
    document.body.removeChild(document.body.firstChild);
  jest.restoreAllMocks();
  jest.clearAllMocks();
});
it("groups tool permissions and saves identifiers through the existing edit guard", async () => {
  await select();
  tools.emit([
    {
      name: "github_read_file",
      category: "GitHub",
      description: "Read a file",
      readOnly: true,
      available: true
    },
    {
      name: "approval",
      category: "GitHub",
      requiresApproval: true,
      available: false
    }
  ]);
  await flush();
  expect(root.querySelector("legend").textContent).toContain("GitHub");
  expect(field("Tool_Configuration__c")).toBeNull();
  const inputs = [...root.querySelectorAll("lightning-input")];
  expect(inputs.find((i) => i.name === "approval").disabled).toBe(true);
  const tool = inputs.find((i) => i.name === "github_read_file");
  tool.checked = true;
  tool.dispatchEvent(new CustomEvent("change"));
  await flush();
  button("Save").click();
  await flush();
  expect(updateRecord).toHaveBeenCalledWith(
    { fields: { Id: "a01", Tool_Configuration__c: '["github_read_file"]' } },
    { ifUnmodifiedSince: "version1" }
  );
});
it("renders summaries, searches, loads and handles no matches", async () => {
  expect(root.querySelector("button").textContent).toContain("Developer");
  const input =
    root.querySelector('[type="search"]') ||
    root.querySelector("lightning-input");
  input.value = "Other";
  input.dispatchEvent(new CustomEvent("change"));
  await flush();
  expect(list.getLastConfig().search).toBe("Other");
  expect(root.querySelector("lightning-spinner")).toBeTruthy();
  list.emit([]);
  await flush();
  expect(root.textContent).toContain("No agents found");
});
it("loads detail, locks the key and updates only changes with a concurrency guard", async () => {
  await select();
  expect(field("Agent_Key__c").disabled).toBe(true);
  expect(field("Agent_Role__c").options[1].value).toBe("Developer");
  change("Name", "Revised");
  button("Save").click();
  await flush();
  expect(updateRecord).toHaveBeenCalledWith(
    { fields: { Id: "a01", Name: "Revised" } },
    { ifUnmodifiedSince: "version1" }
  );
  expect(refreshApex).toHaveBeenCalledTimes(1);
});
it("creates once and refreshes the list", async () => {
  createRecord.mockResolvedValueOnce({ id: "new" });
  change("Name", "New");
  change("Agent_Key__c", "new");
  button("Save").click();
  button("Save").click();
  await flush();
  expect(createRecord).toHaveBeenCalledTimes(1);
  expect(createRecord).toHaveBeenCalledWith({
    apiName: "AI_Agent__c",
    fields: { Name: "New", Agent_Key__c: "new" }
  });
  expect(refreshApex).toHaveBeenCalled();
  expect(getRecord.getLastConfig().recordId).toBe("new");
});
it("recognizes unique case-sensitive slots and preserves whitespace", async () => {
  const text = "  {{a}} {{a}}\n{{_b2}} {{A}} {{1x}} {{x + y}} ";
  change("User_Prompt_Template__c", text);
  await flush();
  expect(
    [...root.querySelectorAll(".variables lightning-badge")].map((b) => b.label)
  ).toEqual(["a", "_b2", "A"]);
  expect(field("User_Prompt_Template__c").value).toBe(text);
});
it("retains edits and shows validation feedback", async () => {
  createRecord.mockRejectedValueOnce({
    body: {
      output: { fieldErrors: { Agent_Key__c: [{ message: "Duplicate key" }] } }
    }
  });
  change("Name", "Retain");
  change("Agent_Key__c", "alpha");
  button("Save").click();
  await flush();
  expect(root.textContent).toContain("Duplicate key");
  expect(field("Name").value).toBe("Retain");
  expect(refreshApex).not.toHaveBeenCalled();
});
it("asks before switching or resetting a dirty draft", async () => {
  const confirm = jest
    .spyOn(Confirm, "open")
    .mockResolvedValueOnce(false)
    .mockResolvedValueOnce(true);
  change("Name", "Stay");
  root.querySelector("button").click();
  await flush();
  expect(field("Name").value).toBe("Stay");
  button("Reset").click();
  await flush();
  expect(confirm).toHaveBeenCalledTimes(2);
  expect(field("Name").value).toBe("");
});
it("clones into an inactive draft with a new key and no audit data", async () => {
  await select();
  button("Clone Agent").click();
  await flush();
  expect(field("Agent_Key__c").value).toBe("");
  expect(field("Agent_Key__c").required).toBe(true);
  expect(field("Is_Active__c").checked).toBe(false);
  change("Agent_Key__c", "copy");
  createRecord.mockResolvedValueOnce({ id: "copy" });
  button("Save").click();
  await flush();
  expect(createRecord.mock.calls[0][0].fields).toEqual({
    ...record,
    Is_Active__c: false,
    Agent_Key__c: "copy"
  });
});
it("preserves stale edits on conflict", async () => {
  await select();
  updateRecord.mockRejectedValueOnce({ status: 412 });
  change("Name", "Local");
  button("Save").click();
  await flush();
  expect(root.textContent).toContain("changed elsewhere");
  expect(field("Name").value).toBe("Local");
});

it("keeps blank optional limits blank on clone", async () => {
  await select();
  getRecord.emit({
    id: row.Id,
    fields: {
      ...Object.fromEntries(
        Object.entries(record).map(([key, value]) => [key, { value }])
      ),
      Max_Output_Tokens__c: { value: null },
      LastModifiedDate: { value: "version2" }
    }
  });
  await flush();
  button("Clone Agent").click();
  await flush();
  change("Agent_Key__c", "copy");
  createRecord.mockResolvedValueOnce({ id: "copy" });
  button("Save").click();
  await flush();
  expect(createRecord.mock.calls[0][0].fields.Max_Output_Tokens__c).toBeNull();
});
it("pages using the last displayed name and ID", async () => {
  list.emit(Array.from({ length: 51 }, (_, i) => ({ ...row, Id: String(i) })));
  await flush();
  expect(root.querySelectorAll("button")).toHaveLength(50);
  button("Next").click();
  await flush();
  expect(list.getLastConfig().afterId).toBe("49");
  list.emit([row]);
  await flush();
  button("Previous").click();
  await flush();
  expect(list.getLastConfig().afterId).toBeNull();
});
it("requires activation settings and can start a fresh agent", async () => {
  await select();
  expect(field("System_Prompt__c").required).toBe(true);
  button("New Agent").click();
  await flush();
  expect(field("Agent_Key__c").disabled).toBe(false);
  expect(field("Name").value).toBe("");
});
jest.mock(
  "@salesforce/apex/AgentTestingController.previewPrompt",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AgentTestingController.executeAgent",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
it("only tests a saved clean agent and passes unique saved slots", async () => {
  expect(button("Test Agent").disabled).toBe(true);
  await select();
  change("Name", "Unsaved");
  await flush();
  expect(button("Test Agent").disabled).toBe(true);
  change("Name", "Alpha");
  await flush();
  button("Test Agent").click();
  await flush();
  const tester = root.querySelector("c-agent-tester");
  expect(tester.context.variables).toEqual(["item"]);
  tester.dispatchEvent(new CustomEvent("activity", { detail: true }));
  await flush();
  expect(button("Edit Configuration").disabled).toBe(true);
  expect(button("New Agent").disabled).toBe(true);
  tester.dispatchEvent(new CustomEvent("activity", { detail: false }));
  await flush();
  button("Edit Configuration").click();
  await flush();
  expect(field("Name").value).toBe("Alpha");
});
