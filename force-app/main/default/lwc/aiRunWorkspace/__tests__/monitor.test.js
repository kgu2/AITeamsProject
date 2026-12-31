import testStatus from "@salesforce/apex/AIRunController.testStatus";
jest.mock(
  "@salesforce/apex/AIRunController.testStatus",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import retryPull from "@salesforce/apex/AIRunController.retryPull";
jest.mock(
  "@salesforce/apex/AIRunController.retryPull",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import pullStatus from "@salesforce/apex/AIRunController.pullStatus";
jest.mock(
  "@salesforce/apex/AIRunController.pullStatus",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import { createElement } from "lwc";
import linkedStep from "@salesforce/apex/AIApprovalController.linkedStep";
import { MessageContext, publish } from "lightning/messageService";
jest.mock(
  "@salesforce/apex/AIApprovalController.linkedStep",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import older from "@salesforce/apex/AIRunController.older";
jest.mock(
  "@salesforce/apex/AIRunController.older",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import Workspace from "c/aiRunWorkspace";
import review from "@salesforce/apex/AIApprovalController.review";
jest.mock(
  "@salesforce/apex/AIApprovalController.review",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import Confirm from "lightning/confirm";
import { CurrentPageReference } from "lightning/navigation";
jest.mock("lightning/confirm", () => ({ open: jest.fn() }), { virtual: true });
import dashboard from "@salesforce/apex/AIRunController.dashboard";
jest.mock(
  "@salesforce/apex/AIRunController.dashboard",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import workflows from "@salesforce/apex/AIRunController.workflows";
jest.mock(
  "@salesforce/apex/AIRunController.workflows",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import page from "@salesforce/apex/AIRunController.page";
jest.mock(
  "@salesforce/apex/AIRunController.page",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import detail from "@salesforce/apex/AIRunController.detail";
jest.mock(
  "@salesforce/apex/AIRunController.detail",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import inspect from "@salesforce/apex/AIRunController.inspect";
jest.mock(
  "@salesforce/apex/AIRunController.inspect",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
import cancel from "@salesforce/apex/AIRunController.cancel";
jest.mock(
  "@salesforce/apex/AIRunController.cancel",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
const flush = async () => {
  await new Promise((resolve) => require("timers").setImmediate(resolve));
};
const row = {
  Id: "r",
  Name: "RUN-1",
  Status__c: "In Progress",
  Current_Node_Key__c: "ba",
  Completed_Steps__c: 1,
  Total_Tokens__c: 0
};
const step = {
  Id: "step",
  Node_Key__c: "ba",
  Node_Type__c: "agent",
  Sequence__c: 2,
  Attempt_Number__c: 1,
  Status__c: "Failed",
  Total_Tokens__c: 0,
  Next_Retry_At__c: "2026-01-01"
};
const data = {
  run: row,
  plan: {
    nodes: [
      { id: "ba", label: "Analyst", targets: ["ok"] },
      { id: "ok" },
      { id: "other" }
    ]
  },
  phase: "Waiting",
  attempts: [step],
  canCancel: true
};
const done = {
  ...data,
  run: { ...row, Status__c: "Completed" },
  phase: "Completed",
  attempts: [
    {
      ...step,
      Id: "second",
      Attempt_Number__c: 2,
      Status__c: "Completed",
      Outcome__c: "success",
      Next_Retry_At__c: null
    },
    step
  ]
};
let root, el;
const btn = (label) =>
  [...root.querySelectorAll("lightning-button")].find((b) => b.label === label);
const select = async () => {
  btn("RUN-1").click();
  await flush();
};
beforeEach(async () => {
  jest.useFakeTimers();
  jest.resetAllMocks();
  dashboard.mockResolvedValue({
    counts: { Queued: 1 },
    total: 1,
    tokens: 42,
    rate: 50
  });
  workflows.mockResolvedValue([]);
  page.mockResolvedValue({
    rows: [row],
    phases: { r: "Waiting" },
    retries: {},
    more: false
  });
  detail.mockResolvedValue(data);
  inspect.mockResolvedValue({ output: "<script>untrusted</script>" });
  el = createElement("c-ai-run-workspace", { is: Workspace });
  document.body.appendChild(el);
  root = el.shadowRoot;
  await flush();
});
afterEach(() => {
  if (el.isConnected) document.body.removeChild(el);
  jest.useRealTimers();
});
it("shows the sanitized tool round and call timeline", async () => {
  detail.mockResolvedValue({
    ...data,
    toolNode: "ba",
    toolStatus: "Queued",
    toolTrace: JSON.stringify({
      phase: "Tools",
      rounds: 2,
      calls: 1,
      retries: 1,
      tokens: 80,
      events: ["github_read_file · README.md · truncated"]
    })
  });
  await select();
  const trace = [...root.querySelectorAll("lightning-formatted-text")].find(
    (t) => t.value?.includes("README.md")
  );
  expect(trace.value).toContain("Model rounds 2");
  expect(trace.value).toContain("Retries 1");
});
it("opens an older approval instead of a later waiting gate and handles revoked access", async () => {
  const gate = {
    ...step,
    Node_Type__c: "approval",
    Status__c: "Waiting for Approval"
  };
  detail.mockResolvedValue({ ...data, attempts: [gate], truncated: true });
  linkedStep.mockResolvedValue({
    Id: "old",
    Node_Type__c: "approval",
    Status__c: "Completed"
  });
  review.mockResolvedValue(null);
  const route = (id) =>
    CurrentPageReference.emit({
      attributes: { apiName: "Run_Monitoring" },
      state: { c__runId: "r", c__stepId: id }
    });
  route("old");
  await flush();
  expect(linkedStep).toHaveBeenCalledWith({ runId: "r", stepId: "old" });
  expect(root.querySelector("c-ai-approval-review").target.stepId).toBe("old");
  route("step");
  await flush();
  expect(root.querySelector("c-ai-approval-review").target.stepId).toBe("step");
  linkedStep.mockRejectedValue({ body: { message: "Review unavailable" } });
  route("denied");
  await flush();
  expect(root.querySelector("c-ai-approval-review")).toBeNull();
  expect(root.textContent).toContain("Review unavailable");
});
it("opens the waiting gate and refreshes history after a decision", async () => {
  MessageContext.emit({});
  const gate = {
    ...step,
    Node_Type__c: "approval",
    Status__c: "Waiting for Approval",
    Next_Retry_At__c: null
  };
  detail.mockResolvedValue({
    ...data,
    phase: "Waiting for Approval",
    run: { ...row, Status__c: "Waiting for Approval" },
    attempts: [gate]
  });
  review.mockResolvedValue(null);
  await select();
  const panel = root.querySelector("c-ai-approval-review");
  expect(panel.target.stepId).toBe("step");
  expect(
    root.querySelector('article[data-status="Waiting for Approval"]')
  ).toBeTruthy();
  jest.advanceTimersByTime(59999);
  await flush();
  expect(detail).toHaveBeenCalledTimes(1);
  detail.mockResolvedValue({
    ...done,
    phase: "Rejected",
    run: { ...row, Status__c: "Rejected" },
    attempts: [{ ...gate, Status__c: "Completed", Outcome__c: "Rejected" }]
  });
  publish.mockClear();
  panel.dispatchEvent(new CustomEvent("reviewchange"));
  expect(publish).toHaveBeenCalledTimes(1);
  await flush();
  expect(detail).toHaveBeenCalledTimes(2);
  expect(panel.target.status).toBe("Completed");
  expect(btn("Cancel run")).toBeUndefined();
  expect(root.textContent).toContain("Rejected");
});
it("shows metrics, filters and handles deep links", async () => {
  expect(root.textContent).toContain("50%");
  const term = root.querySelector("lightning-input");
  term.value = "Alpha";
  term.dispatchEvent(new CustomEvent("change"));
  btn("Search").click();
  await flush();
  expect(page).toHaveBeenLastCalledWith(
    expect.objectContaining({ term: "Alpha" })
  );
  CurrentPageReference.emit({
    attributes: { apiName: "Run_Monitoring" },
    state: { c__runId: "r" }
  });
  await flush();
  expect(root.textContent).toContain("Analyst");
  expect(root.textContent).toContain("Possible future");
  expect(root.textContent).toContain("Unvisited");
  expect(root.textContent).toContain("Total unknown");
});
it("separates the initial execution from a new revision with a technical retry", async () => {
  detail.mockResolvedValue({
    ...data,
    run: { ...row, Completed_Steps__c: 3 },
    attempts: [
      {
        ...step,
        Id: "retry",
        Sequence__c: 4,
        Attempt_Number__c: 2,
        Execution_Key__c: "r:ba:4:2:revision:1",
        Status__c: "Queued",
        Next_Retry_At__c: null
      },
      {
        ...step,
        Id: "first",
        Sequence__c: 4,
        Execution_Key__c: "r:ba:4:1:revision:1"
      },
      { ...step, Status__c: "Completed", Next_Retry_At__c: null }
    ]
  });
  await select();
  expect(root.textContent).toContain("Initial execution");
  expect(root.textContent).toContain("Revision 1");
  expect(btn("Attempt 2 · Technical retry · Queued")).toBeTruthy();
});
it("joins retries across history pages", async () => {
  detail.mockResolvedValue({
    ...done,
    attempts: [done.attempts[0]],
    truncated: true
  });
  older.mockResolvedValue({ attempts: [step], truncated: false });
  await select();
  btn("Load earlier attempts").click();
  await flush();
  expect(older).toHaveBeenCalledWith({ runId: "r", beforeStep: "second" });
  expect(btn("Attempt 1 · Failed")).toBeTruthy();
  expect(btn("Attempt 2 · Technical retry · Completed")).toBeTruthy();
  expect(btn("Load earlier attempts")).toBeUndefined();
});
it("clears the previous deliverable when a same-run review link is denied", async () => {
  detail.mockResolvedValue(done);
  await select();
  btn("Attempt 1 · Failed").click();
  await flush();
  expect(root.querySelector("pre")).toBeTruthy();
  linkedStep.mockRejectedValue({ body: { message: "Review unavailable" } });
  CurrentPageReference.emit({
    attributes: { apiName: "Run_Monitoring" },
    state: { c__runId: "r", c__stepId: "denied" }
  });
  await flush();
  expect(root.textContent).toContain("Review unavailable");
  expect(root.querySelector("pre")).toBeNull();
  btn("Attempt 1 · Failed").click();
  await flush();
  expect(root.querySelector("pre")).toBeTruthy();
});
it("retains failed attempts and renders plain text safely", async () => {
  detail.mockResolvedValue(done);
  await select();
  expect(btn("Attempt 2 · Technical retry · Completed")).toBeTruthy();
  btn("Attempt 1 · Failed").click();
  await flush();
  expect(inspect).toHaveBeenCalledWith({ runId: "r", stepId: "step" });
  expect(root.querySelector("pre").textContent).toBe(
    "<script>untrusted</script>"
  );
  expect(root.querySelector("script")).toBeNull();
});
it("waits ten seconds, prevents overlap and stops on terminal state", async () => {
  await select();
  let resolve;
  detail.mockImplementationOnce(
    () =>
      new Promise((r) => {
        resolve = r;
      })
  );
  jest.advanceTimersByTime(9999);
  expect(detail).toHaveBeenCalledTimes(1);
  jest.advanceTimersByTime(40000);
  await flush();
  expect(detail).toHaveBeenCalledTimes(2);
  resolve(done);
  await flush();
  expect(btn("Attempt 2 · Technical retry · Completed")).toBeTruthy();
  expect(btn("Attempt 1 · Failed")).toBeTruthy();
  jest.advanceTimersByTime(60000);
  expect(detail).toHaveBeenCalledTimes(2);
});
it("pauses on hidden tabs and stops when leaving the monitor", async () => {
  const visibility = jest.spyOn(document, "visibilityState", "get");
  try {
    await select();
    visibility.mockReturnValue("hidden");
    document.dispatchEvent(new CustomEvent("visibilitychange"));
    jest.advanceTimersByTime(60000);
    expect(detail).toHaveBeenCalledTimes(1);
    visibility.mockReturnValue("visible");
    document.dispatchEvent(new CustomEvent("visibilitychange"));
    await flush();
    expect(detail).toHaveBeenCalledTimes(2);
    CurrentPageReference.emit({ attributes: { apiName: "Requirements" } });
    await flush();
    jest.advanceTimersByTime(60000);
    expect(detail).toHaveBeenCalledTimes(2);
  } finally {
    visibility.mockRestore();
  }
});
it("backs off after failure and cleans up on disconnect", async () => {
  detail.mockResolvedValue({ ...data, phase: "Running" });
  await select();
  detail.mockRejectedValueOnce({ body: { message: "Refresh failed" } });
  jest.advanceTimersByTime(5000);
  await flush();
  expect(root.textContent).toContain("Refresh failed");
  jest.advanceTimersByTime(9999);
  expect(detail).toHaveBeenCalledTimes(2);
  jest.advanceTimersByTime(1);
  await flush();
  expect(detail).toHaveBeenCalledTimes(3);
  document.body.removeChild(el);
  jest.advanceTimersByTime(60000);
  expect(detail).toHaveBeenCalledTimes(3);
});
it("requires confirmation and waits for persisted cancellation", async () => {
  await select();
  Confirm.open.mockResolvedValueOnce(false).mockResolvedValueOnce(true);
  btn("Cancel run").click();
  await flush();
  expect(cancel).not.toHaveBeenCalled();
  let finish;
  cancel.mockImplementationOnce(
    () =>
      new Promise((r) => {
        finish = r;
      })
  );
  btn("Cancel run").click();
  await flush();
  expect(root.textContent).toContain("Cancellation requested");
  expect(btn("Cancel run").disabled).toBe(true);
  detail.mockResolvedValue({
    ...done,
    phase: "Cancelled",
    run: { ...row, Status__c: "Cancelled" }
  });
  finish();
  await flush();
  expect(btn("Cancel run")).toBeUndefined();
  expect(cancel).toHaveBeenCalledTimes(1);
});

it("retrieves the tracked PR and refreshes its independent status", async () => {
  detail.mockResolvedValue({
    ...done,
    attempts: [{ ...done.attempts[0], Node_Type__c: "createPullRequest" }]
  });
  const pull = {
    prNumber: 7,
    url: "https://github.com/org/demo/pull/7",
    status: "Draft"
  };
  pullStatus
    .mockResolvedValueOnce(JSON.stringify(pull))
    .mockResolvedValueOnce(JSON.stringify({ ...pull, status: "Out of Sync" }));
  inspect.mockResolvedValue({ publicationResult: "068result" });
  await select();
  root.querySelector('[data-step="second"]').click();
  await flush();
  expect(
    root.querySelector('a[href="https://github.com/org/demo/pull/7"]')
  ).toBeTruthy();
  expect(root.textContent).toContain("AgentOps never merges pull requests");
  expect(
    root.querySelector(
      'a[href="/sfc/servlet.shepherd/version/download/068result"]'
    )
  ).toBeTruthy();
  btn("Refresh Pull Request Status").click();
  await flush();
  expect(root.textContent).not.toContain("AgentOps never merges");
  expect(pullStatus).toHaveBeenLastCalledWith({
    runId: "r",
    stepId: "second",
    refresh: true
  });
  expect(root.textContent).toContain("Out of Sync");
});

it("shows QA failures and links only pinned Salesforce evidence", async () => {
  detail.mockResolvedValue({
    ...data,
    qa: {
      outcome: "Failed",
      reportId: "068" + "a".repeat(15),
      assessment: {
        summary: "Independent checks",
        failed: 1,
        passed: 0,
        limitations: "Browser unsupported",
        testVersion: "https://example.invalid/foreign-file",
        cases: [
          {
            caseId: "TC1",
            criterion: "AC1",
            status: "Failed",
            severity: "Major",
            actual: "<script>3</script>",
            expectedJson: "4",
            defect: "Wrong sum",
            recommendation: "Check the operands"
          }
        ]
      }
    }
  });
  await select();
  const section = root.querySelector('[aria-label="Independent QA"]');
  expect(section.textContent).toContain("Independent QA · Failed");
  expect(section.textContent).toContain("Wrong sum");
  expect(section.textContent).toContain("Major");
  expect(section.textContent).toContain("AC1 TC1");
  expect(section.textContent).toContain("Browser unsupported");
  expect(section.querySelector("script")).toBeNull();
  expect(section.querySelectorAll("a")).toHaveLength(1);
  expect(section.querySelector("a").href).toContain("version/download/068");
});
it("shows the failed candidate and the validated revision separately", async () => {
  detail.mockResolvedValue({
    ...data,
    debugging: {
      revisions: 1,
      cap: 3,
      verifiedVersion: "068final",
      reason: "VALIDATED",
      history: [
        {
          ordinal: 1,
          status: "Failed",
          classification: "COMPILATION",
          diagnostic: "probe.js syntax error"
        },
        {
          ordinal: 2,
          status: "Verified",
          checks: "syntax passed",
          explanation: "Closed the function"
        }
      ]
    }
  });
  await select();
  for (const message of [
    "Implementation attempt 2",
    "VALIDATED",
    "probe.js syntax error",
    "syntax passed",
    "Closed the function",
    "068final"
  ])
    expect(root.textContent).toContain(message);
});
it("separates baseline, successful reads, cache hits and failed attempts", async () => {
  const baseline = {
    repository: "org/repo",
    branch: "main",
    commitSha: "a".repeat(40),
    instructionStatus: "SUCCESS",
    instructionBlobSha: "b".repeat(40),
    status: "PINNED"
  };
  detail.mockResolvedValue({ ...data, baseline });
  inspect.mockResolvedValue({
    input: "private prompt",
    output: "answer",
    toolTrace: JSON.stringify({
      baseline,
      commitSha: baseline.commitSha,
      phase: "Completed",
      rounds: 3,
      calls: 3,
      events: ["read_file failed"],
      instructions: "SUCCESS",
      activity: {
        file: {
          tool: "read_file",
          path: "src/Main.cls",
          status: "OK",
          blobSha: "c".repeat(40),
          compacted: true
        },
        cached: {
          tool: "read_file",
          path: "cached.cls",
          status: "OK",
          cached: true
        },
        denied: { tool: "read_file", path: "failed.cls", status: "FORBIDDEN" }
      },
      inputs: [{ node: "dev", versionId: "068input" }],
      generated: { node: "qa", versionId: "068output" }
    })
  });
  await select();
  expect(root.textContent).toContain("org/repo");
  expect(root.textContent).toContain(baseline.commitSha);
  expect(root.textContent).toContain(baseline.instructionBlobSha);
  root.querySelector('[data-step="step"]').click();
  await flush();
  const findDetail = (label) =>
    [...root.querySelectorAll("details")].find(
      (d) => d.querySelector("summary").textContent === label
    );
  const files = findDetail("Successful file reads").textContent;
  expect(files).toContain("src/Main.cls");
  expect(files).toContain("c".repeat(40));
  expect(files).toContain("compacted");
  expect(files).not.toContain("failed.cls");
  expect(files).not.toContain("cached.cls");
  expect(findDetail("Input").hasAttribute("open")).toBe(false);
  expect(findDetail("Output").hasAttribute("open")).toBe(false);
  expect(findDetail("Artifact references").textContent).toContain("068output");
  expect(
    findDetail("Artifact references").querySelector("lightning-formatted-text")
      .value
  ).toContain("068input");
});
it("marks historical assessments and shows the input version", async () => {
  inspect.mockResolvedValue({
    superseded: true,
    reviewed: '{"developer":"068old"}',
    output: "old report"
  });
  await select();
  root.querySelector('[data-step="step"]').click();
  await flush();
  expect(root.textContent).toContain("Superseded");
  expect(root.textContent).toContain("068old");
  expect(btn("Retry Pull Request")).toBeUndefined();
});
it("confirms a PR-only retry and sends only the failed attempt and run", async () => {
  detail.mockResolvedValue({
    ...done,
    run: { ...row, Status__c: "Failed" },
    attempts: [
      { ...step, Node_Type__c: "createPullRequest", Next_Retry_At__c: null }
    ]
  });
  inspect.mockResolvedValue({
    canRetryPull: true,
    sourceNode: "publish",
    error: "Check access"
  });
  await select();
  root.querySelector('[data-step="step"]').click();
  await flush();
  Confirm.open.mockResolvedValueOnce(false).mockResolvedValueOnce(true);
  btn("Retry Pull Request").click();
  await flush();
  expect(retryPull).not.toHaveBeenCalled();
  btn("Retry Pull Request").click();
  await flush();
  expect(retryPull).toHaveBeenCalledWith({ runId: "r", stepId: "step" });
});

it("shows CI evidence and refreshes without a dispatch", async () => {
  detail.mockResolvedValue({
    ...done,
    debugging: {
      revisions: 1,
      cap: 3,
      history: [
        {
          ordinal: 1,
          gateStep: "second",
          sourceId: "068prior",
          applicationCorrelation: "agentops-previous"
        }
      ]
    },
    attempts: [{ ...done.attempts[0], Node_Type__c: "runAutomatedTests" }]
  });
  testStatus
    .mockResolvedValueOnce(
      JSON.stringify({
        phase: "FAILED",
        conclusion: "failure",
        failures: ["Unit / Assertions"],
        plan: { versionId: "patch-version" },
        execution: {
          validation: {
            operations: [
              {
                operation: "unit",
                status: "failed",
                durationMs: 100,
                exitCode: 1,
                stderr: "assertion failed",
                junit:
                  "<testsuites><!-- tests 2 --><!-- suites 0 --><!-- pass 1 --><!-- fail 1 --><!-- cancelled 0 --><!-- skipped 0 --><!-- todo 0 --><!-- duration_ms 100 --></testsuites>",
                truncated: true
              }
            ]
          }
        },
        jobs: [{ id: 1, name: "Unit", steps: [] }]
      })
    )
    .mockResolvedValueOnce(JSON.stringify({ phase: "STALE_OR_UNVERIFIED" }));
  await select();
  root.querySelector('[data-step="second"]').click();
  await flush();
  expect(root.textContent).toContain("Unit / Assertions");
  expect(root.textContent).toContain("Change set 068prior");
  expect(root.textContent).toContain("Application agentops-previous");
  expect(root.textContent).toContain("assertion failed");
  expect(root.textContent).toContain("Exit code 1");
  expect(root.textContent).toContain("Reported tests 2");
  btn("Refresh Test Status").click();
  await flush();
  expect(testStatus).toHaveBeenLastCalledWith({
    runId: "r",
    stepId: "second",
    refresh: true
  });
  expect(root.textContent).toContain("STALE_OR_UNVERIFIED");
});

it.each([
  [null, "Awaiting first checkpoint"],
  [
    '{"phase":"CANCELLED","problem":"External execution may continue"}',
    "CANCELLED"
  ]
])("renders a test status without jobs or artifacts", async (raw, phase) => {
  const log = jest.spyOn(console, "error").mockImplementation(() => {});
  const warn = jest.spyOn(console, "warn").mockImplementation(() => {});
  detail.mockResolvedValue({
    ...done,
    attempts: [{ ...done.attempts[0], Node_Type__c: "runAutomatedTests" }]
  });
  testStatus.mockResolvedValue(raw);
  await select();
  root.querySelector('[data-step="second"]').click();
  await flush();
  const messages = [...log.mock.calls, ...warn.mock.calls].flat().join(" ");
  log.mockRestore();
  warn.mockRestore();
  expect(root.textContent).toContain(phase);
  expect(messages).not.toContain("Invalid template iteration");
});

it("separates current from historical results across feedback cycles", async () => {
  const file = "068" + "f".repeat(15);
  const attempt = (Id, seq, status) => ({
    ...step,
    Id,
    Sequence__c: seq,
    Status__c: status,
    Next_Retry_At__c: null
  });
  detail.mockResolvedValue({
    ...data,
    plan: { nodes: [...data.plan.nodes, { id: "quality", label: "QA gate" }] },
    attempts: [attempt("new", 5, "Completed"), attempt("old", 2, "Completed")],
    feedback: {
      current: { ba: "new" },
      remaining: 2,
      implementation: { patchVersion: "patch-two", patchHash: "hash-two" },
      state: {
        cap: 3,
        revisions: 1,
        agentRuns: 5,
        maxAgents: 24,
        externalRuns: 4,
        maxExternal: 20,
        reason: "REPEATED_FEEDBACK",
        history: [
          {
            ordinal: 1,
            firstSequence: 4,
            automatic: true,
            source: "quality",
            target: "ba",
            kind: "QA",
            category: "implementation",
            reason: "BLOCKING_FEEDBACK",
            outcome: "Revising",
            defects: ["<script>probe</script> returned 2"],
            explanation: "Return one",
            feedbackVersion: file,
            previous: { patchVersion: "patch-one" },
            revised: { patchVersion: "patch-two", patchHash: "hash-two" },
            invalidated: { ba: "old", quality: "gate" },
            results: [{ node: "ba", stepId: "new", status: "Completed" }]
          }
        ]
      }
    }
  });
  await select();
  const section = root.querySelector('[aria-label="Feedback and revisions"]');
  for (const text of [
    "1 of 3",
    "2 remaining",
    "QA gate → Analyst",
    "returned 2",
    "Previous implementation patch-one",
    "Revised implementation patch-two",
    "Still to rerun · QA gate",
    "Rerun · Analyst Completed",
    "Repeated feedback",
    "External runs 4 of 20"
  ])
    expect(section.textContent.replace(/\s+/g, " ")).toContain(text);
  expect(section.querySelector("script")).toBeNull();
  expect(section.querySelector("a").href).toContain(file);
  const nodes = [...root.querySelectorAll("article.node")];
  const stale = (n) =>
    [...n.querySelectorAll("lightning-badge")].some(
      (b) => b.label === "Historical"
    );
  expect(nodes.map(stale)).toEqual([true, false]);
  expect(nodes[1].textContent).toContain("Cycle 1");
  await btn("Refresh").click();
  await flush();
  expect(detail).toHaveBeenLastCalledWith({ runId: "r", includePlan: true });
});
it("names the active agent and shows publication state without opening a step", async () => {
  const plan = {
    nodes: [
      { id: "ba", label: "Analyst", agent: "business_analyst", targets: [] },
      { id: "publish", type: "publishChanges" }
    ]
  };
  detail.mockResolvedValue({ ...data, plan });
  await select();
  const publication = () =>
    root.querySelector('[aria-label="Publication"]').textContent;
  expect(root.textContent).toContain("Analyst (business_analyst)");
  expect(publication()).toContain("Waits for final approval");
  detail.mockResolvedValue({
    ...done,
    plan,
    publication: {
      status: "Pull request open",
      pullStatus: "Draft",
      number: 7,
      url: "https://github.com/org/demo/pull/7",
      branch: "agentops/q/r",
      commit: "abc"
    }
  });
  btn("Refresh").click();
  await flush();
  await flush();
  expect(publication()).toContain("Pull request Draft");
  expect(publication()).toContain("Open pull request #7");
  detail.mockResolvedValue({
    ...done,
    run: { ...row, Status__c: "Failed" },
    plan,
    publication: { status: "Failed", error: "Target branch changed" }
  });
  btn("Refresh").click();
  await flush();
  await flush();
  expect(publication()).toContain("Target branch changed");
});
