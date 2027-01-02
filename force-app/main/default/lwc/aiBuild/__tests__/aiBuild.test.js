import { createElement } from "lwc";
import Component from "c/aiBuild";
import Confirm from "lightning/confirm";
import { CurrentPageReference, nav } from "lightning/navigation";
import home from "@salesforce/apex/AIBuildController.home";
import start from "@salesforce/apex/AIBuildController.start";
import retry from "@salesforce/apex/AIBuildController.retry";
import resume from "@salesforce/apex/AIBuildController.resume";
import progress from "@salesforce/apex/AIBuildController.progress";
import result from "@salesforce/apex/AIBuildController.result";
import delivery from "@salesforce/apex/AIBuildController.delivery";
import cancel from "@salesforce/apex/AIRunController.cancel";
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
jest.mock(
  "@salesforce/apex/AIBuildController.home",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIBuildController.start",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIBuildController.retry",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIBuildController.resume",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIBuildController.progress",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIBuildController.result",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIBuildController.delivery",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIRunController.cancel",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock("lightning/confirm", () => ({
  __esModule: true,
  default: { open: jest.fn() }
}));
const flush = () =>
  new Promise((resolve) => require("timers").setImmediate(resolve));
const build = {
  runId: "run",
  number: "RUN-1",
  name: "Owner card",
  request: "Show the owner",
  state: "working",
  phase: "Design",
  canCancel: true,
  checks: "pending",
  steps: [
    { key: "a", label: "Understand", state: "done" },
    { key: "b", label: "Design", state: "working" },
    { key: "c", label: "Build", state: "todo" }
  ],
  results: [{ stepId: "s1", title: "What we understood" }]
};
const page = {
  projects: [{ id: "p", name: "Demo", problem: null }],
  builds: [
    {
      runId: "run",
      name: "Owner card",
      state: "approval",
      created: "2026-12-29T10:00:00.000Z"
    }
  ]
};
let root;
async function mount(id, data = page) {
  home.mockResolvedValue(data);
  const el = createElement("c-ai-build", { is: Component });
  document.body.appendChild(el);
  root = el.shadowRoot;
  CurrentPageReference.emit({
    attributes: { apiName: "AgentOps_Build" },
    state: id ? { c__runId: id } : {}
  });
  await flush();
}
const button = (label) =>
  [...root.querySelectorAll("lightning-button")].find((b) => b.label === label);
const type = (value) => {
  const box = root.querySelector("lightning-textarea");
  box.value = value;
  box.dispatchEvent(new CustomEvent("change"));
};
afterEach(() => {
  while (document.body.firstChild)
    document.body.removeChild(document.body.firstChild);
  jest.clearAllMocks();
  delivery.mockReset();
  jest.useRealTimers();
});

it("starts a build from one sentence", async () => {
  await mount();
  expect(button("Build it").disabled).toBe(true);
  expect(root.querySelector("lightning-combobox")).toBeNull();
  type("Show the owner");
  await flush();
  start.mockResolvedValue("run");
  progress.mockResolvedValue(build);
  button("Build it").click();
  await flush();
  expect(start).toHaveBeenCalledWith({
    projectId: "p",
    request: "Show the owner",
    details: ""
  });
  expect(nav.mock.calls[0][0].state).toEqual({ c__runId: "run" });
  expect(root.querySelector("h1").textContent).toBe("Owner card");
  expect(root.querySelector("li[aria-current=step]").textContent).toContain(
    "Design"
  );
});
it("keeps the text when a build cannot start", async () => {
  await mount();
  type("Show the owner");
  await flush();
  start.mockRejectedValue({ body: { message: "Not available" } });
  button("Build it").click();
  await flush();
  expect(root.querySelector("[role=alert]").textContent).toBe("Not available");
  expect(root.querySelector("lightning-textarea").value).toBe("Show the owner");
});
it("explains setup problems", async () => {
  await mount(null, { projects: [], builds: [] });
  expect(root.textContent).toContain("No project is set up");
  document.body.removeChild(document.body.firstChild);
  await mount(null, {
    projects: [
      { id: "p", name: "Demo", problem: "Not connected" },
      { id: "q", name: "Other", problem: null }
    ],
    builds: []
  });
  expect(root.querySelector("lightning-combobox").options).toHaveLength(2);
  expect(root.textContent).toContain("Not connected");
});
it("warns before the monthly budget is used up", async () => {
  await mount(null, {
    projects: [
      { id: "p", name: "Demo", problem: null, notice: "Used 85% this month." }
    ],
    builds: []
  });
  expect(root.textContent).toContain("Used 85% this month.");
});
it("puts the approval on the page and refreshes after a decision", async () => {
  progress.mockResolvedValue({
    ...build,
    state: "approval",
    approvalStep: "gate"
  });
  await mount("run");
  const card = root.querySelector("c-ai-build-approval");
  expect(card.stepId).toBe("gate");
  progress.mockResolvedValue(build);
  card.dispatchEvent(
    new CustomEvent("decided", { detail: { message: "Approved" } })
  );
  await flush();
  expect(progress).toHaveBeenCalledTimes(2);
  expect(root.querySelector("c-ai-build-approval")).toBeNull();
});
it("links only to GitHub and reports checks truthfully", async () => {
  progress.mockResolvedValue({
    ...build,
    state: "done",
    checks: "passed",
    pull: { url: "https://github.com/org/demo/pull/1" }
  });
  await mount("run");
  expect(root.textContent).toContain("automatic checks passed");
  expect(root.querySelector("a").href).toBe(
    "https://github.com/org/demo/pull/1"
  );
  document.body.removeChild(document.body.firstChild);
  progress.mockResolvedValue({
    ...build,
    state: "done",
    checks: "none",
    pull: { url: "https://github.com/org/demo/pull/1" }
  });
  await mount("run");
  expect(root.textContent).toContain("No automatic checks were confirmed");
  document.body.removeChild(document.body.firstChild);
  progress.mockResolvedValue({
    ...build,
    state: "done",
    pull: { url: "https://example.com" }
  });
  await mount("run");
  expect(root.querySelector("a")).toBeNull();
});
it("says why a build stopped and lets the user edit the request", async () => {
  progress.mockResolvedValue({
    ...build,
    state: "stopped",
    reason: "The automatic checks found a problem.",
    advice: "Do not merge.",
    problems: ["Expected one card"]
  });
  await mount("run");
  expect(root.textContent).toContain("Do not merge.");
  expect(root.querySelector("li.wrap").textContent).toBe("Expected one card");
  button("Edit the request").click();
  await flush();
  expect(root.querySelector("lightning-textarea").value).toBe("Show the owner");
});
it("tries again and opens the new attempt", async () => {
  progress.mockResolvedValue({ ...build, state: "cancelled" });
  await mount("run");
  retry.mockResolvedValue("run2");
  button("Try again").click();
  await flush();
  expect(progress).toHaveBeenLastCalledWith({ runId: "run2" });
});
it("continues a stopped build in the same run", async () => {
  progress.mockResolvedValue({
    ...build,
    state: "stopped",
    reason: "OpenAI was not available.",
    advice: "Select Continue.",
    canContinue: true
  });
  await mount("run");
  expect(button("Start over")).toBeTruthy();
  expect(button("Try again")).toBeUndefined();
  resume.mockResolvedValue(undefined);
  progress.mockResolvedValue(build);
  button("Continue").click();
  await flush();
  expect(resume).toHaveBeenCalledWith({ runId: "run" });
  expect(retry).not.toHaveBeenCalled();
  expect(button("Continue")).toBeUndefined();
});
it("shows a result once it is opened", async () => {
  progress.mockResolvedValue(build);
  await mount("run");
  result.mockResolvedValue("# Goal");
  root.querySelector("button[data-id=s1]").click();
  await flush();
  expect(root.querySelector("c-ai-build-document").body).toBe("# Goal");
});
it("cancels only after confirmation", async () => {
  progress.mockResolvedValue(build);
  await mount("run");
  const stop = [...root.querySelectorAll("button")].find((b) =>
    b.textContent.includes("Cancel this build")
  );
  Confirm.open.mockResolvedValueOnce(false);
  stop.click();
  await flush();
  expect(cancel).not.toHaveBeenCalled();
  Confirm.open.mockResolvedValueOnce(true);
  stop.click();
  await flush();
  expect(cancel).toHaveBeenCalledWith({ runId: "run" });
});
it("updates by itself until the build ends", async () => {
  jest.useFakeTimers();
  progress.mockResolvedValue(build);
  await mount("run");
  expect(progress).toHaveBeenCalledTimes(1);
  progress.mockResolvedValue({ ...build, state: "done" });
  jest.advanceTimersByTime(10000);
  await flush();
  expect(progress).toHaveBeenCalledTimes(2);
  jest.advanceTimersByTime(120000);
  await flush();
  expect(progress).toHaveBeenCalledTimes(2);
});

it("shows when each build was started", async () => {
  await mount();
  expect(root.querySelector("lightning-relative-date-time").value).toBe(
    Date.UTC(2026, 11, 29, 10)
  );
});

it("asks for the missing detail instead of repeating the build", async () => {
  progress.mockResolvedValue({
    ...build,
    state: "stopped",
    reason: "Missing detail",
    advice: "Add it",
    unclear: true
  });
  await mount("run");
  expect(button("Try again")).toBeUndefined();
  expect(button("Edit the request").variant).toBe("brand");
});

const finished = {
  ...build,
  state: "done",
  checks: "passed",
  pull: { url: "https://github.com/org/demo/pull/1" }
};
it("follows a merged change until it is in Salesforce", async () => {
  jest.useFakeTimers();
  progress.mockResolvedValue(finished);
  delivery.mockResolvedValue({ state: "draft", deploys: true });
  await mount("run");
  expect(root.querySelector("[role=status]").textContent).toBe(
    "Ready to merge"
  );
  expect(root.textContent).toContain("also deploys it to Salesforce");
  delivery.mockResolvedValue({ state: "deploying" });
  jest.advanceTimersByTime(30000);
  await flush();
  expect(root.textContent).toContain("is being deployed");
  expect(root.textContent).not.toContain("mark it ready");
  delivery.mockResolvedValue({
    state: "deployed",
    url: "https://github.com/org/demo/actions/runs/9",
    notes: ["Admin profile"]
  });
  jest.advanceTimersByTime(10000);
  await flush();
  expect(root.querySelector("[role=status]").textContent).toBe("Deployed");
  expect(root.textContent).toContain("Admin profile");
  jest.advanceTimersByTime(300000);
  await flush();
  expect(delivery).toHaveBeenCalledTimes(3);
});
it("starts a fix with the reported deployment problem", async () => {
  progress.mockResolvedValue(finished);
  delivery.mockResolvedValue({
    state: "failed",
    url: "https://example.com",
    problems: ["Unknown field"]
  });
  await mount("run");
  expect(root.textContent).toContain("its deployment failed");
  expect(root.textContent).not.toContain("Open the deployment");
  button("Start a fix").click();
  await flush();
  const text = root.querySelector("lightning-textarea").value;
  expect(text).toContain('"Owner card"');
  expect(text).toContain("- Unknown field");
  expect(start).not.toHaveBeenCalled();
});
it("does not claim a deployment when GitHub cannot be read", async () => {
  progress.mockResolvedValue(finished);
  delivery.mockRejectedValue(new Error("offline"));
  await mount("run");
  expect(root.querySelector("[role=status]").textContent).toBe("Finished");
  expect(root.textContent).toContain("automatic checks passed");
  expect(root.textContent).not.toContain("in Salesforce");
});
it("shows in the list what reached Salesforce", async () => {
  delivery.mockResolvedValue({ state: "deployed" });
  await mount(null, {
    ...page,
    builds: [
      { ...page.builds[0], state: "done" },
      { ...page.builds[0], runId: "two", state: "stopped" }
    ]
  });
  await flush();
  expect(delivery).toHaveBeenCalledTimes(1);
  expect(
    [...root.querySelectorAll(".build .status")].map((x) => x.textContent)
  ).toEqual(["Deployed", "Stopped"]);
});
