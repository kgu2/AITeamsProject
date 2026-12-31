import { createElement } from "lwc";
import Review from "c/aiApprovalReview";
import Confirm from "lightning/confirm";
jest.mock("lightning/confirm", () => ({ open: jest.fn() }), { virtual: true });
import publication from "@salesforce/apex/AIApprovalController.publication";
import publishChanges from "@salesforce/apex/AIApprovalController.publishChanges";
jest.mock(
  "@salesforce/apex/AIApprovalController.publication",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIApprovalController.publishChanges",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import review from "@salesforce/apex/AIApprovalController.review";
jest.mock(
  "@salesforce/apex/AIApprovalController.review",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import deliverable from "@salesforce/apex/AIApprovalController.deliverable";
jest.mock(
  "@salesforce/apex/AIApprovalController.deliverable",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import decide from "@salesforce/apex/AIApprovalController.decide";
jest.mock(
  "@salesforce/apex/AIApprovalController.decide",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
const flush = () =>
  new Promise((resolve) => require("timers").setImmediate(resolve));
const pending = {
  approvalName: "APR-1",
  runName: "RUN-1",
  stepName: "Legal review",
  reviewer: "Casey",
  canDecide: true,
  approval: {
    Id: "a",
    Status__c: "Pending",
    Instructions__c: "Check scope",
    Context_JSON__c: '{"summary":"Original brief"}'
  },
  sources: []
};
const closed = {
  ...pending,
  canDecide: false,
  decidedBy: "Casey",
  approval: {
    Id: "a",
    Status__c: "Rejected",
    Comments__c: "Revise scope",
    Decision_At__c: "2026-12-01T00:00:00Z"
  }
};
const revisable = {
  ...pending,
  targetAgent: "solution_architect",
  revisionNumber: 1,
  maxRevisions: 2,
  remainingRevisions: 1
};
let el, root, changed;
function mount() {
  el = createElement("c-ai-approval-review", { is: Review });
  el.target = { stepId: "s", status: "Waiting for Approval" };
  changed = jest.fn();
  el.addEventListener("reviewchange", changed);
  document.body.appendChild(el);
  root = el.shadowRoot;
}
const button = (action) => root.querySelector('[data-action="' + action + '"]');
const comment = (value) => {
  const input = root.querySelector("lightning-textarea");
  input.value = value;
  input.dispatchEvent(new CustomEvent("change"));
};
beforeEach(() => {
  jest.resetAllMocks();
  review.mockResolvedValue(pending);
  Confirm.open.mockResolvedValue(true);
  decide.mockResolvedValue(undefined);
});
afterEach(() => el.remove());
it("confirms a revision, sends only feedback and attempt identity, then refreshes once", async () => {
  review.mockResolvedValue(revisable);
  mount();
  await flush();
  expect(root.textContent).toContain("Revision 1 of 2");
  expect(root.textContent).toContain("1 remaining");
  comment("   ");
  button("requestChanges").click();
  await flush();
  expect(Confirm.open).not.toHaveBeenCalled();
  expect(root.textContent).toContain("Describe the changes");
  comment("  Revise scope  ");
  review.mockResolvedValue({
    ...closed,
    approval: { ...closed.approval, Status__c: "Changes Requested" }
  });
  button("requestChanges").click();
  button("requestChanges").click();
  await flush();
  expect(Confirm.open.mock.calls[0][0].message).toContain("solution_architect");
  expect(Confirm.open.mock.calls[0][0].message).toContain("another approval");
  expect(decide).toHaveBeenCalledTimes(1);
  expect(decide).toHaveBeenCalledWith({
    stepId: "s",
    approvalId: "a",
    action: "requestChanges",
    comments: "Revise scope"
  });
  expect(changed).toHaveBeenCalledTimes(1);
  expect(button("requestChanges")).toBeNull();
});
it("keeps approval and rejection at the limit", async () => {
  review.mockResolvedValue({
    ...revisable,
    revisionNumber: 2,
    remainingRevisions: 0
  });
  mount();
  await flush();
  expect(root.textContent).toContain("0 remaining");
  expect(button("requestChanges")).toBeNull();
  expect(button("approve")).toBeTruthy();
  expect(button("reject")).toBeTruthy();
});
it("preserves feedback on a failed revision and hides controls from other viewers", async () => {
  review.mockResolvedValue(revisable);
  decide.mockRejectedValue({ body: { message: "Revision unavailable" } });
  mount();
  await flush();
  comment("Revise");
  button("requestChanges").click();
  await flush();
  expect(root.textContent).toContain("Revision unavailable");
  expect(root.querySelector("lightning-textarea").value).toBe("Revise");
  review.mockResolvedValue({ ...revisable, canDecide: false });
  el.target = { stepId: "different", status: "Waiting for Approval" };
  await flush();
  expect(button("requestChanges")).toBeNull();
});
it("shows loading, an accessible error and an empty retry", async () => {
  review
    .mockRejectedValueOnce({ body: { message: "Access denied" } })
    .mockResolvedValueOnce(null);
  mount();
  expect(root.querySelector("lightning-spinner")).toBeTruthy();
  await flush();
  expect(root.textContent).toContain("Access denied");
  root.querySelector("lightning-button").click();
  await flush();
  expect(root.textContent).toContain("No approval");
});
it("renders assigned review context, escaped Markdown and the exact file version", async () => {
  review.mockResolvedValue({
    ...pending,
    sources: [
      { Id: "agent", Node_Key__c: "ba", Sequence__c: 1, Attempt_Number__c: 1 }
    ]
  });
  deliverable.mockResolvedValue({
    body: "# Draft <script>unsafe</script>",
    versionId: "068old",
    title: "Spec"
  });
  mount();
  await flush();
  expect(root.textContent).toContain("Original brief");
  expect(root.textContent).toContain("Check scope");
  expect(root.querySelector("pre").textContent).toContain("<script>");
  expect(root.querySelector("script")).toBeNull();
  expect(root.querySelector("a").href).toContain("/version/download/068old");
  expect(deliverable).toHaveBeenCalledWith({
    stepId: "s",
    approvalId: "a",
    sourceId: "agent"
  });
  expect(button("approve")).toBeTruthy();
  expect(button("reject")).toBeTruthy();
  expect(root.querySelectorAll("[data-action]")).toHaveLength(2);
});
it.each([
  { ...pending, canDecide: false },
  closed,
  { ...pending, approval: { Status__c: "Cancelled" } }
])("does not expose decision controls in read-only mode", async (value) => {
  review.mockResolvedValue(value);
  mount();
  await flush();
  expect(button("approve")).toBeNull();
  expect(button("reject")).toBeNull();
  expect(root.querySelector("lightning-textarea")).toBeNull();
  expect(root.textContent).toContain(
    value.approval.Comments__c || "No review comments."
  );
});
it("requires trimmed feedback and confirms the terminal effect", async () => {
  mount();
  await flush();
  comment("   ");
  button("reject").click();
  await flush();
  expect(root.textContent).toContain("Enter a reason");
  expect(Confirm.open).not.toHaveBeenCalled();
  comment("  Revise scope  ");
  review.mockResolvedValue(closed);
  button("reject").click();
  await flush();
  expect(Confirm.open.mock.calls[0][0].message).toContain("terminates");
  expect(decide).toHaveBeenCalledWith({
    stepId: "s",
    approvalId: "a",
    action: "reject",
    comments: "Revise scope"
  });
  expect(changed).toHaveBeenCalledTimes(1);
  expect(button("reject")).toBeNull();
});
it("discards confirmation after the review disconnects and reconnects", async () => {
  let confirm;
  Confirm.open.mockReturnValue(new Promise((resolve) => (confirm = resolve)));
  mount();
  await flush();
  button("approve").click();
  el.remove();
  document.body.appendChild(el);
  confirm(true);
  await flush();
  expect(decide).not.toHaveBeenCalled();
  expect(button("approve").disabled).toBe(false);
});
it("submits a confirmed approval once after an unchanged timeline refresh", async () => {
  let confirm;
  Confirm.open.mockReturnValue(new Promise((resolve) => (confirm = resolve)));
  mount();
  await flush();
  button("approve").click();
  el.target = { stepId: "s", status: "Waiting for Approval" };
  confirm(true);
  await flush();
  expect(decide).toHaveBeenCalledTimes(1);
  expect(decide).toHaveBeenCalledWith({
    stepId: "s",
    approvalId: "a",
    action: "approve",
    comments: ""
  });
  expect(changed).toHaveBeenCalledTimes(1);
});
it("honors a dismissed confirmation", async () => {
  Confirm.open.mockResolvedValue(false);
  mount();
  await flush();
  button("approve").click();
  await flush();
  expect(decide).not.toHaveBeenCalled();
  expect(changed).not.toHaveBeenCalled();
  expect(button("approve").disabled).toBe(false);
});
it("waits for the server and blocks duplicate approval requests", async () => {
  let finish;
  decide.mockImplementation(
    () =>
      new Promise((resolve) => {
        finish = resolve;
      })
  );
  mount();
  await flush();
  button("approve").click();
  button("approve").click();
  await flush();
  expect(Confirm.open).toHaveBeenCalledTimes(1);
  expect(Confirm.open.mock.calls[0][0].message).toContain("resumes");
  expect(decide).toHaveBeenCalledTimes(1);
  expect(button("reject").disabled).toBe(true);
  expect(changed).not.toHaveBeenCalled();
  review.mockResolvedValue({ ...closed, approval: { Status__c: "Approved" } });
  finish();
  await flush();
  expect(changed).toHaveBeenCalledTimes(1);
  expect(review).toHaveBeenCalledTimes(2);
  expect(button("approve")).toBeNull();
});
it("refreshes a conflicted decision and keeps retryable feedback", async () => {
  decide.mockRejectedValue({ body: { message: "Record locked" } });
  mount();
  await flush();
  comment("keep me");
  button("reject").click();
  await flush();
  expect(root.textContent).toContain("Record locked");
  expect(root.querySelector("lightning-textarea").value).toBe("keep me");
  expect(changed).toHaveBeenCalledTimes(1);
  review.mockResolvedValue(closed);
  button("approve").click();
  await flush();
  expect(button("approve")).toBeNull();
  expect(root.textContent).toContain("Revise scope");
});
it("drops stale responses when another gate is selected", async () => {
  let finish;
  review
    .mockImplementationOnce(
      () =>
        new Promise((resolve) => {
          finish = resolve;
        })
    )
    .mockResolvedValue(closed);
  mount();
  el.target = { stepId: "old", status: "Completed" };
  await flush();
  finish(pending);
  await flush();
  expect(button("approve")).toBeNull();
  expect(root.textContent).toContain("Revise scope");
});
it("shows the exact pair and submits only an approved record id", async () => {
  review.mockResolvedValue({
    ...closed,
    approval: { Id: "a", Status__c: "Approved" }
  });
  publication.mockResolvedValue(
    JSON.stringify({
      state: {
        phase: "Approved",
        verifiedPatch: "068verified",
        patchHash: "verified-digest",
        validationReport: "068report",
        snap: { owner: "org", repo: "demo", branch: "main" }
      },
      artifact: {
        proposal: {
          files: [{ operation: "UPDATE", path: "doc.md", content: "new text" }]
        },
        evidence: { originals: { "doc.md": "old text" } }
      }
    })
  );
  mount();
  await flush();
  expect(root.textContent).toContain("old text");
  expect(root.textContent).toContain("new text");
  expect(root.textContent).toContain("068verified");
  expect(root.textContent).toContain("verified-digest");
  expect(root.textContent).toContain("068report");
  expect(publishChanges).not.toHaveBeenCalled();
  Array.from(root.querySelectorAll("lightning-button"))
    .find((b) => b.label === "Publish or retry")
    .click();
  await flush();
  expect(publishChanges).toHaveBeenCalledWith({
    approvalId: "a",
    cancel: false
  });
});

const routed = {
  ...revisable,
  targetAgent: "developer",
  targets: [
    { category: "implementation", node: "dev", agent: "developer" },
    { category: "design", node: "design", agent: "solution_architect" }
  ]
};
it("preselects the responsible agent and sends another chosen target", async () => {
  review.mockResolvedValue(routed);
  mount();
  await flush();
  const picker = () => root.querySelector('[data-field="category"]');
  expect(picker().value).toBe("implementation");
  expect(root.textContent).not.toContain("need a new approval");
  picker().dispatchEvent(
    new CustomEvent("change", { detail: { value: "design" } })
  );
  await flush();
  expect(root.textContent).toContain("need a new approval");
  comment("Change the interface");
  button("requestChanges").click();
  await flush();
  expect(Confirm.open.mock.calls[0][0].message).toContain("solution_architect");
  expect(decide).toHaveBeenCalledWith({
    stepId: "s",
    approvalId: "a",
    action: "requestChanges",
    comments: "Change the interface",
    category: "design"
  });
});
it("requires an answer before resuming a paused workflow", async () => {
  review.mockResolvedValue({
    ...routed,
    escalation: {
      cycle: 2,
      source: "review",
      category: "requirement",
      reason: "CLARIFICATION_REQUIRED",
      detail: "Which currency?",
      question: true
    }
  });
  mount();
  await flush();
  expect(root.textContent).toContain("Which currency?");
  button("approve").click();
  await flush();
  expect(root.textContent).toContain("Answer the reported blocker");
  expect(decide).not.toHaveBeenCalled();
  comment("Use euros");
  button("approve").click();
  await flush();
  expect(decide).toHaveBeenCalledWith({
    stepId: "s",
    approvalId: "a",
    action: "approve",
    comments: "Use euros"
  });
});

const evidence = {
  ready: true,
  gates: [
    { kind: "validation", node: "inspect", label: "Apply", status: "Passed" },
    { kind: "qa", node: "verify", label: "QA", status: "Passed" },
    { kind: "review", node: "review", label: "Review", status: "Passed" }
  ],
  checks: [
    {
      id: "unit",
      source: "Developer validation",
      name: "unit",
      status: "passed"
    }
  ],
  cases: [
    {
      id: "TC1",
      criterion: "AC1",
      requirement: "Add two",
      description: "Adds two to a number",
      status: "Passed",
      expected: "4",
      actual: "4"
    }
  ],
  reviews: [
    {
      summary: "Readable change",
      recommendation: "APPROVE",
      findings: [
        {
          blocking: false,
          severity: "Minor",
          file: "probe.js",
          issue: "Consider a comment",
          recommendation: "Add one"
        }
      ]
    }
  ],
  limitations: ["Not executed: lint."],
  diff: "diff --git a/probe.js b/probe.js"
};
const release = (changes = {}) =>
  JSON.stringify({
    state: {
      phase: "Validated",
      identity: "approval-identity",
      attempt: 3,
      version: "068change",
      branch: "agentops/requirement/run",
      workflow: "RELEASE_V1",
      requirementText: "Add two to a number",
      design: "Export one function",
      revisions: ["Implementation 1 · Failed"],
      snap: { owner: "org", repo: "demo", branch: "main", commitSha: "base" }
    },
    artifact: { proposal: { files: [] }, evidence: { originals: {} } },
    evidence,
    ...changes
  });
it("shows the exact implementation, its evidence and approves that identity", async () => {
  publication.mockResolvedValue(release());
  mount();
  await flush();
  for (const text of [
    "Implementation 3",
    "approval-identity",
    "Ready to approve",
    "Developer validation · unit · passed",
    "AC1 · TC1 · Passed",
    "Code review · Approved",
    "Not blocking · Minor · probe.js · Consider a comment",
    "Not executed: lint.",
    "Add two to a number",
    "Export one function",
    "Implementation 1 · Failed",
    "diff --git a/probe.js"
  ])
    expect(root.textContent.replace(/\s+/g, " ")).toContain(text);
  button("approve").click();
  await flush();
  expect(Confirm.open.mock.calls[0][0].message).toContain("implementation 3");
  expect(decide).toHaveBeenCalledWith({
    stepId: "s",
    approvalId: "a",
    action: "approve",
    comments: "",
    identity: "approval-identity"
  });
});
it("blocks approval and names the missing gate", async () => {
  publication.mockResolvedValue(
    release({
      problem: "MISSING_QA. Required independent QA has no passing result.",
      evidence: {
        ...evidence,
        ready: false,
        cases: [],
        gates: [
          {
            kind: "qa",
            node: "verify",
            label: "QA",
            status: "Blocked",
            detail: "MISSING_QA"
          }
        ]
      }
    })
  );
  mount();
  await flush();
  expect(root.querySelector('[data-id="readiness"]').textContent.trim()).toBe(
    "Not ready to approve"
  );
  expect(root.textContent).toContain("Independent QA · QA · Blocked");
  expect(root.textContent).toContain("MISSING_QA");
  expect(button("approve").disabled).toBe(true);
  expect(button("reject").disabled).toBe(false);
});
it("keeps an approval opened before readiness records usable", async () => {
  publication.mockResolvedValue(
    release({
      state: { ...JSON.parse(release()).state, identity: null },
      evidence: { ready: false, gates: null, limitations: [] }
    })
  );
  mount();
  await flush();
  expect(root.textContent).toContain("Checked when you decide");
  button("approve").click();
  await flush();
  expect(decide.mock.calls[0][0]).not.toHaveProperty("identity");
});
