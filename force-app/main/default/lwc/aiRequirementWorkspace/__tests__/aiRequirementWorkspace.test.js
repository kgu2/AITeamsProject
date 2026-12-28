import { createElement } from "lwc";
import Workspace from "c/aiRequirementWorkspace";
import Confirm from "lightning/confirm";
const mockNavigate = jest.fn();
jest.mock("lightning/navigation", () => {
  const NavigationMixin = (Base) =>
    class extends Base {
      navigateRecord(page) {
        mockNavigate(page);
      }
    };
  NavigationMixin.Navigate = "navigateRecord";
  return { NavigationMixin };
});
import catalog from "@salesforce/apex/AIRequirementController.catalog";
jest.mock(
  "@salesforce/apex/AIRequirementController.catalog",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import detail from "@salesforce/apex/AIRequirementController.detail";
jest.mock(
  "@salesforce/apex/AIRequirementController.detail",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import search from "@salesforce/apex/AIRequirementController.search";
jest.mock(
  "@salesforce/apex/AIRequirementController.search",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import launch from "@salesforce/apex/AIRequirementController.launch";
jest.mock(
  "@salesforce/apex/AIRequirementController.launch",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import preview from "@salesforce/apex/AIRequirementController.preview";
jest.mock(
  "@salesforce/apex/AIRequirementController.preview",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import getHistory from "@salesforce/apex/AIRequirementController.history";
jest.mock(
  "@salesforce/apex/AIRequirementController.history",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import saveDraft from "@salesforce/apex/AIRequirementController.saveDraft";
jest.mock(
  "@salesforce/apex/AIRequirementController.saveDraft",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock("lightning/confirm", () => ({ open: jest.fn() }), { virtual: true });
const flush = () =>
  new Promise((resolve) => require("timers").setImmediate(resolve));
let root;
const button = (label) =>
  [...root.querySelectorAll("lightning-button")].find((b) => b.label === label);
const field = (name) =>
  [
    ...root.querySelectorAll(
      "lightning-input,lightning-textarea,lightning-combobox"
    )
  ].find((i) => i.name === name);
function change(name, value) {
  const input = field(name);
  input.value = value;
  input.dispatchEvent(new CustomEvent("change"));
}
const record = {
  Id: "q",
  Name: "Books",
  Description__c: "Renew",
  Workflow__c: "w",
  Status__c: "Draft"
};
beforeEach(async () => {
  jest.clearAllMocks();
  Confirm.open.mockResolvedValue(true);
  catalog.mockResolvedValue([{ Id: "w", Name: "Design", Version__c: 1 }]);
  search.mockResolvedValue([record]);
  preview.mockResolvedValue({ lines: ["Business analyst"] });
  saveDraft.mockResolvedValue({ record, revision: "v" });
  detail.mockResolvedValue({
    record: { ...record, Status__c: "In Progress" },
    revision: "b"
  });
  getHistory.mockResolvedValue([
    { Id: "r", Name: "RUN-01", Status__c: "In Progress", Total_Tokens__c: 42 }
  ]);
  launch.mockResolvedValue({ runId: "r" });
  const element = createElement("c-ai-requirement-workspace", {
    is: Workspace
  });
  document.body.appendChild(element);
  await flush();
  root = element.shadowRoot;
  for (const i of root.querySelectorAll("[data-required]"))
    i.reportValidity = jest.fn(() => !!i.value);
});
afterEach(() => {
  document.body.removeChild(document.body.firstChild);
  jest.restoreAllMocks();
});
it("requires a project for repository workflows only at submission", async () => {
  preview.mockResolvedValue({ requiresProject: true, lines: [] });
  change("Name", "Review");
  change("Description__c", "Read repository");
  change("Workflow__c", "w");
  await flush();
  expect(root.querySelector("lightning-record-picker").label).toContain(
    "required to run"
  );
  button("Submit & Run").click();
  await flush();
  expect(root.textContent).toContain("Select an AI Project");
  expect(launch).not.toHaveBeenCalled();
  expect(Confirm.open).not.toHaveBeenCalled();
  button("Save Draft").click();
  await flush();
  expect(saveDraft).toHaveBeenCalled();
});
it("saves the selected project with the draft", async () => {
  change("Name", "Repository review");
  change("Description__c", "Review the README");
  root
    .querySelector("lightning-record-picker")
    .dispatchEvent(new CustomEvent("change", { detail: { recordId: "p" } }));
  button("Save Draft").click();
  await flush();
  expect(saveDraft.mock.calls[0][0].draft.Project__c).toBe("p");
});
it("requires both fields and saves without a workflow", async () => {
  button("Save Draft").click();
  await flush();
  expect(saveDraft).not.toHaveBeenCalled();
  change("Name", "Books");
  change("Description__c", "Renew");
  button("Save Draft").click();
  await flush();
  expect(saveDraft.mock.calls[0][0].draft.Workflow__c).toBeUndefined();
  expect(launch).not.toHaveBeenCalled();
});
it("previews, confirms once, locks and opens the new run", async () => {
  const navigate = mockNavigate;
  change("Name", "Books");
  change("Description__c", "Renew");
  button("Submit & Run").click();
  await flush();
  expect(launch).not.toHaveBeenCalled();
  change("Workflow__c", "w");
  await flush();
  expect(root.textContent).toContain("Business analyst");
  const submit = button("Submit & Run");
  submit.click();
  submit.click();
  await flush();
  expect(Confirm.open).toHaveBeenCalledTimes(1);
  expect(launch).toHaveBeenCalledTimes(1);
  expect(launch).toHaveBeenCalledWith({
    recordId: "q",
    expected: "v",
    priorRun: null
  });
  expect(field("Name").disabled).toBe(true);
  expect(button("RUN-01")).toBeTruthy();
  button("Open new run").click();
  expect(navigate.mock.calls[0][0]).toEqual({
    type: "standard__navItemPage",
    attributes: { apiName: "Run_Monitoring" },
    state: { c__runId: "r" }
  });
});
it.each(["Failed", "Cancelled"])(
  "retries only the latest %s attempt after confirmation",
  async (status) => {
    detail.mockResolvedValueOnce({
      record: { ...record, Status__c: status },
      revision: "retry"
    });
    getHistory.mockResolvedValueOnce([
      { Id: "latest", Name: "RUN-02", Status__c: status },
      { Id: "older", Name: "RUN-01", Status__c: "Failed" }
    ]);
    button("Books").click();
    await flush();
    expect(field("Name").disabled).toBe(true);
    Confirm.open.mockResolvedValueOnce(false);
    button("Start new attempt").click();
    await flush();
    expect(launch).not.toHaveBeenCalled();
    button("Start new attempt").click();
    await flush();
    expect(launch).toHaveBeenCalledWith({
      recordId: "q",
      expected: "retry",
      priorRun: "latest"
    });
    expect(saveDraft).not.toHaveBeenCalled();
  }
);
it("refreshes a stale draft after another tab wins submission", async () => {
  detail.mockResolvedValueOnce({ record, revision: "original" });
  getHistory.mockResolvedValueOnce([]);
  button("Books").click();
  await flush();
  for (const i of root.querySelectorAll("[data-required]"))
    i.reportValidity = jest.fn(() => true);
  launch.mockRejectedValueOnce({
    body: { message: "Draft changed. Refresh." }
  });
  button("Submit & Run").click();
  await flush();
  expect(root.textContent).toContain("Draft changed. Refresh.");
  button("Refresh").click();
  await flush();
  expect(button("RUN-01")).toBeTruthy();
  expect(button("Submit & Run")).toBeUndefined();
  expect(launch).toHaveBeenCalledTimes(1);
  expect(saveDraft).not.toHaveBeenCalled();
});
it("restores unsaved input when Lightning recreates the tab", async () => {
  change("Name", "Pending edit");
  document.body.removeChild(document.body.firstChild);
  const next = createElement("c-ai-requirement-workspace", { is: Workspace });
  document.body.appendChild(next);
  await flush();
  root = next.shadowRoot;
  expect(field("Name").value).toBe("Pending edit");
  button("New requirement").click();
  await flush();
});
it("preserves edits on discard refusal and server failure", async () => {
  change("Name", "Books");
  change("Description__c", "Renew");
  Confirm.open.mockResolvedValueOnce(false);
  button("New requirement").click();
  await flush();
  saveDraft.mockRejectedValueOnce({ body: { message: "Draft changed" } });
  button("Save Draft").click();
  await flush();
  expect(root.textContent).toContain("Draft changed");
  expect(field("Description__c").value).toBe("Renew");
});
