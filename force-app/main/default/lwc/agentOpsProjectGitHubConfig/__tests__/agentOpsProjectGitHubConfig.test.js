import ciWorkflows from "@salesforce/apex/AIProjectGitHubController.ciWorkflows";
import configureCI from "@salesforce/apex/AIProjectGitHubController.configureCI";
jest.mock(
  "@salesforce/apex/AIProjectGitHubController.ciWorkflows",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIProjectGitHubController.configureCI",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import { createElement } from "lwc";
import Component from "c/agentOpsProjectGitHubConfig";
import { getRecord } from "lightning/uiRecordApi";
import load from "@salesforce/apex/AIProjectGitHubController.load";
jest.mock(
  "@salesforce/apex/AIProjectGitHubController.load",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import save from "@salesforce/apex/AIProjectGitHubController.save";
jest.mock(
  "@salesforce/apex/AIProjectGitHubController.save",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import verify from "@salesforce/apex/AIProjectGitHubController.verify";
jest.mock(
  "@salesforce/apex/AIProjectGitHubController.verify",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import branches from "@salesforce/apex/AIProjectGitHubController.branches";
jest.mock(
  "@salesforce/apex/AIProjectGitHubController.branches",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
const flush = async () => {
  await Promise.resolve();
  await Promise.resolve();
  await Promise.resolve();
};
const config = {
  enabled: true,
  owner: "org",
  repo: "demo",
  target: "",
  canEdit: true,
  version: "1",
  status: "Connected",
  defaultBranch: "main",
  url: "https://github.com/org/demo"
};
let el;
const find = (selector) => el.shadowRoot.querySelector(selector);
const getInput = (name) =>
  Array.from(el.shadowRoot.querySelectorAll("lightning-input")).find(
    (i) => i.name === name
  );
const button = (label) =>
  Array.from(el.shadowRoot.querySelectorAll("lightning-button")).find(
    (b) => b.label === label
  );
async function mount(data = config) {
  load.mockResolvedValue(data);
  el = createElement("c-agent-ops-project-git-hub-config", { is: Component });
  document.body.appendChild(el);
  el.recordId = "one";
  await flush();
}
afterEach(() => {
  while (document.body.firstChild)
    document.body.removeChild(document.body.firstChild);
  jest.clearAllMocks();
});
it("invalidates displayed results and tests only after save", async () => {
  await mount();
  expect(find("lightning-formatted-url").value).toBe(config.url);
  const target = getInput("target");
  target.value = "feature/test";
  target.dispatchEvent(new CustomEvent("change"));
  await flush();
  expect(find("lightning-formatted-url")).toBeNull();
  expect(button("Test Connection").disabled).toBe(true);
  save.mockResolvedValue({
    ...config,
    target: target.value,
    version: "2",
    status: "Not Verified"
  });
  el.shadowRoot.querySelectorAll("lightning-input").forEach((input) => {
    input.reportValidity = () => true;
  });
  button("Save configuration").click();
  await flush();
  expect(save).toHaveBeenCalledWith({
    recordId: "one",
    expected: "1",
    owner: "org",
    repo: "demo",
    enabled: true,
    target: "feature/test"
  });
  verify.mockResolvedValue({
    ...config,
    status: "Failed",
    error: "Branch not found"
  });
  button("Test Connection").click();
  await flush();
  expect(verify).toHaveBeenCalledWith({ recordId: "one", expected: "2" });
  expect(find('[role="alert"]').textContent).toContain("Branch not found");
});
it("offers bounded branch choices and manual input", async () => {
  await mount();
  branches.mockResolvedValue({ names: ["main", "feature/test"], more: true });
  button("Refresh branches").click();
  await flush();
  const combo = find("lightning-combobox");
  expect(combo.options.length).toBe(2);
  combo.dispatchEvent(
    new CustomEvent("change", { detail: { value: "feature/test" } })
  );
  await flush();
  expect(getInput("target").value).toBe("feature/test");
  expect(button("Test Connection").disabled).toBe(true);
});
it("blocks disabled projects and read-only edits", async () => {
  await mount({ ...config, enabled: false, canEdit: false });
  expect(button("Test Connection").disabled).toBe(true);
  expect(find("lightning-input").disabled).toBe(true);
});
it("ignores an older project response", async () => {
  await mount();
  let finish;
  verify.mockReturnValueOnce(
    new Promise((resolve) => {
      finish = resolve;
    })
  );
  button("Test Connection").click();
  await flush();
  expect(button("Refresh branches").disabled).toBe(true);
  load.mockResolvedValueOnce({ ...config, repo: "second" });
  el.recordId = "two";
  await flush();
  finish(config);
  await flush();
  expect(getInput("repo").value).toBe("second");
});
it("refreshes after a standard Salesforce edit", async () => {
  await mount();
  load.mockResolvedValueOnce({
    ...config,
    repo: "updated",
    status: "Not Verified"
  });
  getRecord.emit({
    id: "one",
    fields: { GitHub_Repository__c: { value: "updated" } }
  });
  await flush();
  expect(getInput("repo").value).toBe("updated");
  expect(find("lightning-badge").label).toBe("Not Verified");
});

it("selects approved project CI by id and defaults to monitoring", async () => {
  await mount({ ...config, canManageCI: true });
  ciWorkflows.mockResolvedValue(
    JSON.stringify([
      { label: "CI", value: "42", purpose: "pullRequest" },
      { label: "Inspect", value: "7", purpose: "inspection" }
    ])
  );
  button("Load workflows").click();
  await flush();
  const picker = Array.from(
    el.shadowRoot.querySelectorAll("lightning-combobox")
  ).find((x) => x.name === "workflowId");
  expect(picker.options[0].value).toBe("42");
  picker.dispatchEvent(new CustomEvent("change", { detail: { value: "42" } }));
  await flush();
  configureCI.mockResolvedValue(config);
  button("Save testing policy").click();
  await flush();
  expect(picker.options).toHaveLength(1);
  expect(configureCI.mock.calls[0][0].inspection).toBe(false);
  expect(JSON.parse(configureCI.mock.calls[0][0].settings)).toMatchObject({
    workflowId: 42,
    mode: "MONITOR_EXISTING_RUN",
    minutes: 30,
    intervalMinutes: 1
  });
});

it("keeps separate policies for pull requests and isolated checks", async () => {
  configureCI.mockClear();
  const policy = {
    mode: "MONITOR_EXISTING_RUN",
    name: "Component checks",
    path: ".github/workflows/component-checks.yml",
    workflowId: 42,
    minutes: 30,
    intervalMinutes: 1
  };
  await mount({
    ...config,
    canManageCI: true,
    ciPolicies: JSON.stringify({ pullRequest: policy, inspection: null })
  });
  const box = (name) =>
    Array.from(el.shadowRoot.querySelectorAll("lightning-combobox")).find(
      (x) => x.name === name
    );
  expect(box("workflowId").value).toBe("42");
  const items = Array.from(el.shadowRoot.querySelectorAll("li")).map(
    (x) => x.textContent
  );
  expect(items[0]).toContain("Component checks");
  expect(items[1]).toContain("Not set");

  box("purpose").dispatchEvent(
    new CustomEvent("change", { detail: { value: "inspection" } })
  );
  await flush();
  expect(box("mode").value).toBe("DISPATCH_WORKFLOW");
  expect(box("mode").options.map((x) => x.value)).not.toContain(
    "MONITOR_EXISTING_RUN"
  );
  expect(box("workflowId").options).toHaveLength(0);
  configureCI.mockResolvedValue(config);
  button("Save testing policy").click();
  await flush();
  const sent = configureCI.mock.calls[0][0];
  expect(sent.inspection).toBe(true);
  expect(JSON.parse(sent.settings).correlation).toBe(true);
});
