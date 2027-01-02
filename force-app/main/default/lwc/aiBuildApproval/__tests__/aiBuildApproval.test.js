import { createElement } from "lwc";
import Component from "c/aiBuildApproval";
import { findings, objection } from "../verdict";
import Confirm from "lightning/confirm";
import review from "@salesforce/apex/AIApprovalController.review";
import publication from "@salesforce/apex/AIApprovalController.publication";
import deliverable from "@salesforce/apex/AIApprovalController.deliverable";
import decide from "@salesforce/apex/AIApprovalController.decide";
jest.mock(
  "@salesforce/apex/AIApprovalController.review",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIApprovalController.publication",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIApprovalController.deliverable",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIApprovalController.decide",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock("lightning/confirm", () => ({
  __esModule: true,
  default: { open: jest.fn() }
}));
const flush = () =>
  new Promise((resolve) => require("timers").setImmediate(resolve));
const data = {
  approval: { Id: "approval", Status__c: "Pending" },
  canDecide: true,
  remainingRevisions: 2,
  targetStepId: "s2",
  sources: [
    { Id: "s1", Node_Key__c: "ba" },
    { Id: "s2", Node_Key__c: "architect" }
  ]
};
const code = {
  state: {
    identity: "exact",
    workflowNotice: "Approval authorizes publication.",
    snap: { owner: "org", repo: "demo" }
  },
  artifact: {
    proposal: {
      summary: "Change",
      limitations: "None known",
      tests: "Not run",
      files: [{ path: "a.js", operation: "CREATE", content: "new" }]
    },
    evidence: { originals: {} }
  }
};
let root;
let decided;
async function mount(overrides = {}, git = null, body = "# Plan") {
  review.mockResolvedValue({ ...data, ...overrides });
  publication.mockResolvedValue(git && JSON.stringify(git));
  deliverable.mockResolvedValue({ body });
  decide.mockResolvedValue();
  const el = createElement("c-ai-build-approval", { is: Component });
  el.phase = "Design";
  el.results = [{ stepId: "s1", title: "What we understood" }];
  el.stepId = "gate";
  decided = jest.fn();
  el.addEventListener("decided", decided);
  document.body.appendChild(el);
  root = el.shadowRoot;
  await flush();
}
const button = (label) =>
  [...root.querySelectorAll("lightning-button")].find((b) => b.label === label);
afterEach(() => {
  while (document.body.firstChild)
    document.body.removeChild(document.body.firstChild);
  jest.clearAllMocks();
});

it("shows the document and approves a design", async () => {
  await mount();
  expect(root.querySelector("h2").textContent).toBe("Approve the design");
  expect(root.querySelector("c-ai-build-document").body).toBe("# Plan");
  expect(deliverable.mock.calls[0][0].sourceId).toBe("s2");
  button("Approve").click();
  await flush();
  expect(Confirm.open).not.toHaveBeenCalled();
  expect(decide).toHaveBeenCalledWith({
    stepId: "gate",
    approvalId: "approval",
    action: "approve",
    comments: ""
  });
  expect(decided).toHaveBeenCalled();
  expect(button("Approve").disabled).toBe(true);
});
it("shows the code, confirms and binds the approval to it", async () => {
  await mount({}, code);
  expect(root.querySelector("h2").textContent).toBe("Approve the code changes");
  expect(root.querySelector("c-ai-build-document").body).toContain("a.js");
  expect(root.textContent).toContain("Approval authorizes publication.");
  Confirm.open.mockResolvedValueOnce(false);
  button("Approve and publish").click();
  await flush();
  expect(decide).not.toHaveBeenCalled();
  Confirm.open.mockResolvedValueOnce(true);
  button("Approve and publish").click();
  await flush();
  expect(decide.mock.calls[0][0].identity).toBe("exact");
});
it("does not allow approval when the change is blocked", async () => {
  await mount({}, { ...code, problem: "The target changed." });
  expect(button("Approve and publish").disabled).toBe(true);
  expect(root.textContent).toContain("The target changed.");
});
it("does not offer decisions when evidence cannot be loaded", async () => {
  review.mockResolvedValue(data);
  await mount();
  document.body.removeChild(document.body.firstChild);
  const el = createElement("c-ai-build-approval", { is: Component });
  publication.mockRejectedValue({ body: { message: "Unavailable" } });
  el.stepId = "gate";
  document.body.appendChild(el);
  root = el.shadowRoot;
  await flush();
  expect(root.querySelector("[role=alert]").textContent).toBe("Unavailable");
  expect(button("Approve")).toBeUndefined();
});
it("asks for a comment before changes or rejection", async () => {
  await mount({
    targets: [{ category: "implementation" }, { category: "design" }]
  });
  button("Ask for changes").click();
  await flush();
  button("Send changes").click();
  await flush();
  expect(decide).not.toHaveBeenCalled();
  expect(root.querySelector("lightning-combobox").options).toHaveLength(2);
  const box = root.querySelector("lightning-textarea");
  box.value = "Use a badge";
  box.dispatchEvent(new CustomEvent("change"));
  button("Send changes").click();
  await flush();
  expect(decide.mock.calls[0][0]).toMatchObject({
    action: "requestChanges",
    comments: "Use a badge",
    category: "implementation"
  });
});
it("needs an answer when the agents asked a question", async () => {
  await mount({ escalation: { question: "Which field?", detail: "Blocked" } });
  button("Approve").click();
  await flush();
  expect(decide).not.toHaveBeenCalled();
  expect(root.querySelector("lightning-textarea").label).toBe("Your answer");
});
it("keeps a refused decision open and refreshes the page", async () => {
  await mount();
  decide.mockRejectedValue({ body: { message: "Already decided" } });
  button("Approve").click();
  await flush();
  expect(root.textContent).toContain("Already decided");
  expect(decided).toHaveBeenCalled();
  expect(button("Approve").disabled).toBe(false);
});
it("shows who decides when it is not this user", async () => {
  await mount({ canDecide: false, reviewer: "Pat" });
  expect(root.textContent).toContain("Waiting for Pat to decide");
  expect(button("Approve")).toBeUndefined();
});
it("opens related documents on request", async () => {
  await mount();
  const link = root.querySelector("button[data-id=s1]");
  expect(link.textContent.trim()).toBe("What we understood");
  link.click();
  await flush();
  expect(deliverable).toHaveBeenLastCalledWith({
    stepId: "gate",
    approvalId: "approval",
    sourceId: "s1"
  });
  expect(root.querySelectorAll("c-ai-build-document")).toHaveLength(2);
});

it("puts open questions first and sends the answers", async () => {
  await mount();
  expect(root.querySelector(".question")).toBeNull();
  expect(button("Ask for changes")).toBeTruthy();
  document.body.removeChild(document.body.firstChild);

  await mount(
    {},
    null,
    "# Plan\n- Not a question\n## Open questions\n\n1. Which **color**?\n2. Which `page`?\n\n## Notes\n- Other"
  );
  expect(
    [...root.querySelectorAll(".question li")].map((x) => x.textContent)
  ).toEqual(["Which color?", "Which page?"]);
  expect(button("Approve").disabled).toBe(false);
  button("Answer the questions").click();
  await flush();
  const box = root.querySelector("lightning-textarea");
  expect(box.label).toBe("Your answers");
  box.value = "Blue";
  box.dispatchEvent(new CustomEvent("change"));
  button("Send answers").click();
  await flush();
  expect(decide.mock.calls[0][0]).toMatchObject({
    action: "requestChanges",
    comments: "Blue"
  });
});

describe("agent warnings", () => {
  const review1 =
    "# QA assessment\n\n**Recommendation: Do not approve or deploy this change set.** The XML is broken.\n\n## Findings\n\n### Broken XML\nClose the tag.\n\n## Test plan\nLater";
  it("puts advice against the change first", async () => {
    await mount({}, code, review1);
    expect(root.querySelector(".warning").textContent).toContain(
      "What we understood: Recommendation: Do not approve"
    );
    expect(button("Ask for changes").variant).toBe("brand");
    expect(button("Approve and publish anyway").variant).toBe("neutral");
    Confirm.open.mockResolvedValueOnce(false);
    button("Approve and publish anyway").click();
    await flush();
    expect(Confirm.open.mock.calls[0][0].message).toContain(
      "advise you not to approve"
    );
    button("Ask for changes").click();
    await flush();
    expect(root.querySelector("lightning-textarea").value).toBe(
      "What we understood:\n### Broken XML\nClose the tag."
    );
    button("Send changes").click();
    await flush();
    expect(decide.mock.calls[0][0].comments).toContain("Close the tag.");
  });
  it("stays quiet when the reviewers agree", async () => {
    await mount({}, code, "## Recommendation\n\n**APPROVE.** Do not worry.");
    expect(root.querySelector(".warning")).toBeNull();
    expect(button("Approve and publish").variant).toBe("brand");
  });
  it("says when a review could not be read", async () => {
    deliverable.mockReset();
    await mount();
    document.body.removeChild(document.body.firstChild);
    publication.mockResolvedValue(JSON.stringify(code));
    deliverable.mockImplementation(async ({ sourceId }) => {
      if (sourceId === "s1") throw new Error();
      return {};
    });
    const el = createElement("c-ai-build-approval", { is: Component });
    el.stepId = "gate";
    document.body.appendChild(el);
    root = el.shadowRoot;
    await flush();
    expect(root.textContent).toContain("A review could not be loaded");
  });
  it("recognizes each way a review can object", () => {
    for (const text of [
      "## Final recommendation\n\n**REQUEST_CHANGES** until fixed",
      "HUMAN_REQUIRED\nThe scope changed",
      "## QA decision\n\n**Reject pending correction.** Fix it",
      "**Recommendation: REQUEST_CHANGES.** Broken"
    ])
      expect(objection(text)).toBeTruthy();
    for (const text of [
      null,
      "## Recommendation\nApprove. No blocking issue",
      "## Findings\nThe form must reject empty names",
      "## Design decision\nThe service can reject empty names"
    ])
      expect(objection(text)).toBeNull();
    expect(findings("No headings here", 5)).toBe("No he");
  });
});
describe("automatic tests before the approval", () => {
  const tested = (status, detail, unit = "13 tests passed, 0 failed") => ({
    ...code,
    evidence: {
      gates: [{ kind: "checks", node: "check", status, detail }],
      checks: ["install", "lint", "unit"].map((name) => ({
        id: name,
        source: "Checks before approval",
        name,
        status:
          name === "unit" && /[1-9] failed/.test(unit) ? "failed" : "passed",
        detail: { lint: "6 files, 0 errors", unit }[name]
      }))
    }
  });
  const box = () => root.querySelector("[aria-label='Automatic tests']");
  it("shows the results", async () => {
    await mount({}, tested("Tests passed"));
    expect(box().textContent).toContain("Automatic tests: passed");
    expect(box().textContent).toContain("Code rules: 6 files, 0 errors");
    expect(box().textContent).toContain("Tests: 13 tests passed, 0 failed");
    expect(box().textContent).not.toContain("Preparation");
    expect(button("Approve and publish")).toBeTruthy();
  });
  it("warns about failed tests and offers them as the change request", async () => {
    await mount(
      {},
      tested("Tests failed", null, '12 tests passed, 1 failed\nx "greets": Hi')
    );
    expect(root.querySelector(".warning strong").textContent).toBe(
      "This code did not pass its tests"
    );
    expect(button("Approve and publish anyway")).toBeTruthy();
    button("Ask for changes").click();
    await flush();
    expect(root.querySelector("lightning-textarea").value).toContain(
      'x "greets": Hi'
    );
  });
  it("says why the tests did not run", async () => {
    await mount({}, tested("Tests not run", "GitHub did not finish in time."));
    expect(box().textContent).toContain("GitHub did not finish in time.");
    expect(root.querySelector(".warning")).toBeNull();
  });
  it("shows nothing for workflows without this check", async () => {
    await mount({}, code);
    expect(box()).toBeNull();
  });
});
