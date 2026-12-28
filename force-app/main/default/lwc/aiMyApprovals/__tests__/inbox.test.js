import { createElement } from "lwc";
import Workspace from "c/aiMyApprovals";
import { CurrentPageReference, nav } from "lightning/navigation";
jest.mock("lightning/navigation", () => {
  const actual = jest.requireActual("lightning/navigation");
  const navigate = jest.fn();
  const NavigationMixin = (Base) =>
    class extends Base {
      navigate(page) {
        navigate(page);
      }
    };
  NavigationMixin.Navigate = "navigate";
  return {
    CurrentPageReference: actual.CurrentPageReference,
    NavigationMixin,
    nav: navigate
  };
});
import {
  MessageContext,
  subscribe,
  unsubscribe
} from "lightning/messageService";
import inbox from "@salesforce/apex/AIApprovalController.inbox";
jest.mock(
  "@salesforce/apex/AIApprovalController.inbox",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
const flush = () =>
  new Promise((resolve) => require("timers").setImmediate(resolve));
const row = {
  Id: "a",
  Name: "APR-01",
  Run__c: "run",
  Step_Run__c: "step",
  Run__r: { Name: "RUN-1", Workflow__r: { Name: "Design" } },
  Assigned_To__r: { Name: "Reviewer" },
  Step_Run__r: { Sequence__c: 3, Node_Key__c: "review", Attempt_Number__c: 1 },
  Status__c: "Pending",
  Requested_At__c: "2026-12-01T10:00:00.000Z"
};
const page = { pending: 2, rows: [row], more: true };
const route = (apiName) =>
  CurrentPageReference.emit({ attributes: { apiName } });
let root;
beforeEach(() => {
  inbox.mockResolvedValue(page);
  subscribe.mockReturnValue("sub");

  const el = createElement("c-ai-my-approvals", { is: Workspace });
  document.body.appendChild(el);
  root = el.shadowRoot;
  MessageContext.emit({});
  route("My_Approvals");
});
afterEach(() => {
  while (document.body.firstChild)
    document.body.removeChild(document.body.firstChild);
  jest.restoreAllMocks();
  jest.clearAllMocks();
});
it("renders oldest pending with count and navigates to its exact step", async () => {
  await flush();
  expect(inbox).toHaveBeenCalledWith(
    expect.objectContaining({ status: "Pending" })
  );
  expect(root.textContent).toContain("Pending · 2");
  expect(root.textContent).toContain("APR-01");
  expect(root.textContent).toContain("Design");
  root.querySelector("[data-step]").click();
  expect(nav).toHaveBeenCalledWith(
    expect.objectContaining({ state: { c__runId: "run", c__stepId: "step" } })
  );
});
it("paginates, filters history and opens the resolved attempt", async () => {
  await flush();
  const buttons = () => root.querySelectorAll("button.slds-button_neutral");
  buttons()[1].click();
  await flush();
  expect(inbox).toHaveBeenLastCalledWith(
    expect.objectContaining({ cursorId: "a", cursorTime: row.Requested_At__c })
  );
  buttons()[0].click();
  await flush();
  expect(inbox).toHaveBeenLastCalledWith(
    expect.objectContaining({ cursorId: null })
  );
  inbox.mockResolvedValue({
    ...page,
    rows: [
      {
        ...row,
        Step_Run__c: "prior",
        Status__c: "Changes Requested",
        Decision_At__c: row.Requested_At__c
      }
    ]
  });
  const filter = root.querySelector("select");
  filter.value = "History";
  filter.dispatchEvent(new CustomEvent("change"));
  await flush();
  expect(inbox).toHaveBeenLastCalledWith(
    expect.objectContaining({ status: "History", cursorId: null })
  );
  expect(root.querySelector("tbody").textContent).toContain(
    "Changes Requested"
  );
  root.querySelector("[data-step]").click();
  expect(nav).toHaveBeenCalledWith(
    expect.objectContaining({ state: { c__runId: "run", c__stepId: "prior" } })
  );
});
it("supports refresh, loading, errors, empty lists and search", async () => {
  await flush();
  const refresh = () => root.querySelector("lightning-button").click();
  let resolve;
  inbox.mockReturnValueOnce(
    new Promise((r) => {
      resolve = r;
    })
  );
  refresh();
  await flush();
  expect(root.querySelector("lightning-spinner")).toBeTruthy();
  resolve({ rows: [], pending: 0 });
  await flush();
  expect(root.textContent).toContain("No approvals awaiting");
  inbox.mockResolvedValue({ rows: [], pending: 2 });
  const input = root.querySelector("input");
  input.value = "  absent ";
  input.dispatchEvent(new CustomEvent("input"));
  root.querySelector("form").dispatchEvent(new CustomEvent("submit"));
  await flush();
  expect(inbox).toHaveBeenLastCalledWith(
    expect.objectContaining({ search: "absent" })
  );
  expect(root.textContent).toContain("No approvals match");
  inbox.mockRejectedValueOnce({ body: { message: "No access" } });
  refresh();
  await flush();
  expect(root.querySelector("[role=alert]").textContent).toContain("No access");
});
it("recounts on a decision and tab return and unsubscribes", async () => {
  await flush();
  inbox.mockResolvedValue({ rows: [], pending: 0 });
  subscribe.mock.calls[0][2]();
  await flush();
  expect(root.textContent).toContain("Pending · 0");
  route("Run_Monitoring");
  route("My_Approvals");
  await flush();
  expect(inbox).toHaveBeenCalledTimes(3);
  while (document.body.firstChild)
    document.body.removeChild(document.body.firstChild);
  expect(unsubscribe).toHaveBeenCalledWith("sub");
});
