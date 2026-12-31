import testStatus from "@salesforce/apex/AIRunController.testStatus";
import retryPull from "@salesforce/apex/AIRunController.retryPull";
import pullStatus from "@salesforce/apex/AIRunController.pullStatus";
import { LightningElement, wire } from "lwc";
import { MessageContext, publish } from "lightning/messageService";
import changed from "@salesforce/messageChannel/AIApprovalChanged__c";
import linkedStep from "@salesforce/apex/AIApprovalController.linkedStep";
import { NavigationMixin, CurrentPageReference } from "lightning/navigation";
import Confirm from "lightning/confirm";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import {
  timeline,
  feedbackView,
  currentStep,
  publicationView,
  stamp,
  elapsed,
  version,
  usage
} from "./timeline";
import dashboard from "@salesforce/apex/AIRunController.dashboard";
import workflows from "@salesforce/apex/AIRunController.workflows";
import page from "@salesforce/apex/AIRunController.page";
import detail from "@salesforce/apex/AIRunController.detail";
import inspect from "@salesforce/apex/AIRunController.inspect";
import older from "@salesforce/apex/AIRunController.older";
import cancel from "@salesforce/apex/AIRunController.cancel";
const all = { label: "All", value: "" };
function contextManifest(raw) {
  if (!raw) return null;
  try {
    return JSON.parse(raw);
  } catch {
    return null;
  }
}
function artifactRef(ref) {
  return [
    ref.node,
    ref.stepId && "step " + ref.stepId,
    ref.versionId ? "File version " + ref.versionId : "inline",
    ref.revision && "revision " + ref.revision,
    ref.digest && "digest " + ref.digest
  ]
    .filter(Boolean)
    .join(" · ");
}
function evidence(raw) {
  const t = contextManifest(raw);
  if (!t?.baseline) return null;
  const reads = Object.entries(t.activity || {})
    .filter(
      ([, a]) =>
        ["read_file", "github_read_file"].includes(a.tool) &&
        a.status === "OK" &&
        !a.cached
    )
    .map(([id, a]) => ({
      id,
      path: a.path,
      blob: a.blobSha || "Unavailable",
      flags: [a.truncated && "truncated", a.compacted && "compacted"]
        .filter(Boolean)
        .join(" · ")
    }));
  const refs = (t.inputs || []).map(artifactRef);
  if (t.correction) {
    for (const [label, id] of Object.entries(t.correction))
      if (id) refs.push(label + " · " + id);
  }
  return {
    reads,
    hasReads: reads.length > 0,
    inputs: refs.join("\n"),
    output: t.generated && artifactRef(t.generated),
    limited: t.limited,
    commit: t.commitSha || "No repository tools used",
    calls: t.calls,
    instructions: t.instructions,
    blob: t.instructionBlobSha
  };
}
const options = (values) => values.map((value) => ({ label: value, value }));
export default class AiRunWorkspace extends NavigationMixin(LightningElement) {
  metrics = [];
  rows = [];
  groups = [];
  attempts = [];
  remaining = [];
  flows = [all];
  statuses = [
    all,
    ...options([
      "In Progress",
      "Waiting for Approval",
      "Completed",
      "Rejected",
      "Failed",
      "Cancelled"
    ])
  ];
  sorts = options(["Created", "Started"]);
  filters = { term: "", status: "", workflowId: "", sort: "Created" };
  applied = {};
  cursors = [{}];
  more = false;
  runId;
  run;
  plan;
  phase;
  attempt;
  artifact;
  reviewTarget;
  waitingStep;
  linked;
  @wire(MessageContext) context;
  invalidateInbox() {
    if (this.context) publish(this.context, changed, {});
  }
  reviewChanged() {
    this.invalidateInbox();
    if (this.busy) this.pending = true;
    else this.refresh();
  }
  showReview(item) {
    this.attempt = item;
    this.artifact = null;
    this.reviewTarget = { stepId: item.Id, status: item.Status__c };
  }
  cancelPending = false;
  canCancel = false;
  last;
  error;
  busy = false;
  loading = false;
  failures = 0;
  timer;
  mounted = false;
  refreshState = "";
  away = false;
  pending = false;
  samples;
  get showPlaceholder() {
    return !this.reviewTarget;
  }
  get active() {
    return ["In Progress", "Waiting for Approval"].includes(
      this.run?.Status__c
    );
  }
  get first() {
    return this.cursors.length === 1 || this.busy;
  }
  get nextDisabled() {
    return !this.more || this.busy;
  }
  get cancelDisabled() {
    return this.busy || this.cancelPending || !this.canCancel;
  }
  get empty() {
    return !this.rows.length && !this.loading && !this.error;
  }
  get hasAttempts() {
    return !!this.groups.length;
  }
  get hasOther() {
    return !!this.remaining.length;
  }
  @wire(CurrentPageReference) route(ref) {
    if (!ref) return;
    this.away = ref.attributes?.apiName !== "Run_Monitoring";
    if (this.away) {
      this.stop();
      return;
    }
    const id = ref.state?.c__runId;
    this.linked = ref.state?.c__stepId;
    if (this.linked && id && this.runId === id) {
      this.artifact = null;
      this.reviewTarget = null;
      this.attempt = null;
      if (this.busy) this.pending = true;
      else this.request(() => this.read());
    } else this.choose(id);
  }
  connectedCallback() {
    this.mounted = true;
    document.addEventListener("visibilitychange", this.visibility);
    this.refresh();
  }
  disconnectedCallback() {
    this.mounted = false;
    this.stop();
    document.removeEventListener("visibilitychange", this.visibility);
  }
  visibility = () => {
    this.stop();
    if (document.visibilityState !== "hidden" && this.active && !this.away)
      this.poll();
  };
  stop() {
    clearTimeout(this.timer);
    this.timer = undefined;
  }
  schedule() {
    if (this.timer !== undefined) return;
    this.refreshState = this.active ? "Auto-refresh paused" : "";
    if (
      !this.mounted ||
      document.visibilityState === "hidden" ||
      this.away ||
      !this.active ||
      this.busy
    )
      return;
    const delay =
      (this.phase === "Waiting for Approval"
        ? 60000
        : this.phase === "Waiting"
          ? 10000
          : 5000) *
      2 ** Math.min(4, this.failures);
    this.refreshState =
      "Auto-refresh every " + Math.min(60, delay / 1000) + " s";
    // eslint-disable-next-line @lwc/lwc/no-async-operation
    this.timer = setTimeout(() => this.poll(), Math.min(60000, delay));
  }
  async request(action, background = false) {
    if (this.busy) return;
    this.stop();
    this.busy = true;
    this.loading = !background;
    this.error = "";
    try {
      await action();
      this.failures = 0;
    } catch (e) {
      this.failures++;
      this.error = e.body?.message || e.message || "Unable to refresh runs.";
      if (!background)
        this.dispatchEvent(
          new ShowToastEvent({
            title: "Run Monitoring",
            message: this.error,
            variant: "error"
          })
        );
    } finally {
      this.busy = false;
      this.loading = false;
      if (this.pending && this.mounted && !this.away) {
        this.pending = false;
        this.refresh();
      } else this.schedule();
    }
  }
  async list() {
    const f = this.applied;
    const result = await page({
      term: f.term || "",
      status: f.status || "",
      workflowId: f.workflowId || null,
      startDay: f.startDay || null,
      endDay: f.endDay || null,
      byStart: f.sort === "Started",
      ...this.cursors[this.cursors.length - 1]
    });
    this.more = result.more;
    this.rows = result.rows.map((r) => ({
      ...r,
      workflow: version(r),
      requirement: r.Requirement__r?.Name,
      phase: result.phases[r.Id],
      start: stamp(r.Started_At__c),
      end: stamp(r.Completed_At__c),
      duration: elapsed(
        r,
        ["In Progress", "Waiting for Approval"].includes(r.Status__c)
      ),
      tokens: r.Total_Tokens__c ?? "unknown",
      retries: result.retries[r.Id] ?? 0
    }));
  }
  async summary() {
    const d = await dashboard();
    this.samples = d.samples;
    this.metrics = Object.entries({
      "Total runs": d.total,
      ...Object.fromEntries(
        [
          "Queued",
          "Running",
          "Waiting",
          "Waiting for Approval",
          "Rejected",
          "Completed",
          "Failed",
          "Cancelled"
        ].map((k) => [k, d.counts[k]])
      ),
      "Recorded tokens": d.tokens ?? "Unknown",
      "Avg. completed": d.seconds == null ? "—" : d.seconds + " s",
      "Success rate": d.rate == null ? "—" : d.rate + "%"
    }).map(([label, value]) => ({ label, value }));
  }
  refresh() {
    return this.request(async () => {
      if (this.runId) await this.read();
      await this.list();
      await this.summary();
      const data = await workflows();
      this.flows = [
        all,
        ...data.map((w) => ({
          value: w.Id,
          label: w.Name + " · v" + w.Version__c
        }))
      ];
      this.last = stamp(Date.now());
    });
  }
  poll() {
    if (
      !this.active ||
      this.away ||
      document.visibilityState === "hidden" ||
      !this.mounted
    )
      return undefined;
    return this.request(async () => {
      await this.read();
      if (!this.active) {
        await this.list();
        await this.summary();
      }
    }, true);
  }
  async read() {
    const runId = this.runId;
    const d = await detail({
      runId,
      includePlan:
        !this.plan ||
        !!this.run?.debugging ||
        !!this.run?.qa ||
        !!this.run?.feedback
    });
    if (runId !== this.runId) return;
    this.plan = d.plan || this.plan;
    const r = d.run;
    this.phase = d.phase;
    const baseline =
      d.baseline ||
      contextManifest(d.toolTrace)?.baseline ||
      this.run?.baseline;
    const debug = d.debugging;
    const qa = d.qa;
    const files =
      qa?.assessment &&
      [
        ["Test plan", qa.assessment.planVersion],
        ["QA cases", qa.assessment.testVersion],
        ["QA report", qa.reportId]
      ]
        .filter(([, id]) => /^068[a-zA-Z0-9]{15}$/.test(id))
        .map(([label, id]) => ({
          label,
          id,
          url: "/sfc/servlet.shepherd/version/download/" + id
        }));
    this.run = {
      step: currentStep(r, this.plan),
      publication: publicationView(d.publication, r, this.plan),
      feedback: feedbackView(d.feedback, this.plan),
      qa: qa && {
        ...qa,
        files,
        status:
          qa.outcome ||
          (["Failed", "Cancelled"].includes(r.Status__c)
            ? "Not executed"
            : qa.assessment
              ? "Execution pending"
              : "Plan pending"),
        cases: qa.assessment?.cases?.map((t) => ({
          ...t,
          key: t.caseId || t.criterion
        }))
      },
      debugging: debug && {
        ...debug,
        attempt: debug.revisions + (debug.reopened || 0) + 1,
        state:
          debug.reason ||
          (["Failed", "Cancelled"].includes(r.Status__c)
            ? r.Error_Details__c || r.Status__c
            : r.Current_Node_Key__c === debug.producer
              ? "Developer working"
              : d.phase || r.Status__c)
      },
      baseline: baseline && {
        ...baseline,
        timestamp: stamp(baseline.initializedAt)
      },
      toolTrace: this.traceText(d.toolTrace),
      toolNode: d.toolNode,
      toolStatus: d.toolStatus,
      ...r,
      workflow: version(r),
      requirement: r.Requirement__r?.Name,
      start: stamp(r.Started_At__c),
      end: stamp(r.Completed_At__c),
      deadline: stamp(r.Execution_Deadline__c),
      next: stamp(r.Next_Execution_At__c),
      duration: elapsed(
        r,
        ["In Progress", "Waiting for Approval"].includes(r.Status__c)
      ),
      usage: usage(r),
      budget: r.Max_Tokens__c ?? "unknown",
      balance:
        r.Total_Tokens__c == null || r.Max_Tokens__c == null
          ? "unknown"
          : Math.max(0, r.Max_Tokens__c - r.Total_Tokens__c),
      retries: d.retries,
      truncated: d.truncated
    };
    this.canCancel = d.canCancel;
    this.rows = this.rows.map((row) => {
      if (row.Id !== r.Id) return row;
      return {
        ...row,
        ...this.run,
        phase: d.phase,
        tokens: r.Total_Tokens__c ?? "unknown"
      };
    });
    this.cancelPending = this.active && r.Cancellation_Requested__c;
    const overlap = this.attempts.findIndex(
      (a) => a.Id === d.attempts[d.attempts.length - 1]?.Id
    );
    if (d.truncated && overlap >= 0 && overlap < this.attempts.length - 1) {
      this.attempts = [...d.attempts, ...this.attempts.slice(overlap + 1)];
      this.run.truncated = this.hasOlder;
    } else this.attempts = d.attempts;
    this.hasOlder = this.run.truncated;
    const t = timeline(
      {
        ...d,
        feedback: this.run.feedback,
        attempts: this.attempts,
        truncated: this.hasOlder
      },
      this.plan
    );
    this.groups = t.groups;
    this.remaining = t.remaining;
    this.last = stamp(Date.now());
    const waiting = this.attempts.find(
      (a) =>
        a.Node_Type__c === "approval" &&
        a.Status__c === "Waiting for Approval" &&
        a.Node_Key__c === r.Current_Node_Key__c
    );
    if (this.waitingStep !== waiting?.Id && (this.waitingStep || waiting))
      this.invalidateInbox();
    if (this.linked) {
      const stepId = this.linked;
      const match =
        this.attempts.find(
          (a) => a.Id === stepId && a.Node_Type__c === "approval"
        ) || (await linkedStep({ runId, stepId }));
      if (this.runId !== runId || this.linked !== stepId) return;
      this.linked = null;
      this.showReview(match);
    } else if (waiting && waiting.Id !== this.waitingStep)
      this.showReview(waiting);
    this.waitingStep = waiting?.Id;
    if (this.attempt) {
      const updated = t.groups
        .flatMap((g) => g.items)
        .find((a) => a.Id === this.attempt.Id);
      if (
        updated &&
        (updated.Status__c !== this.attempt.Status__c ||
          updated.Node_Type__c === "runAutomatedTests" ||
          (updated.Node_Type__c === "agent" && updated.Status__c === "Queued"))
      )
        await this.loadAttempt(updated);
    }
  }
  earlier() {
    return this.request(async () => {
      const runId = this.runId;
      const data = await older({
        runId,
        beforeStep: this.attempts[this.attempts.length - 1].Id
      });
      if (runId !== this.runId) return;
      this.attempts = [...this.attempts, ...data.attempts];
      this.hasOlder = data.truncated;
      this.run = { ...this.run, truncated: data.truncated };
      const t = timeline(
        {
          run: this.run,
          feedback: this.run.feedback,
          phase: this.phase,
          attempts: this.attempts,
          truncated: data.truncated
        },
        this.plan
      );
      this.groups = t.groups;
      this.remaining = t.remaining;
    });
  }
  choose(id) {
    if (this.runId !== id) {
      this.stop();
      this.runId = id;
      this.run = null;
      this.attempts = [];
      this.plan = null;
      this.attempt = null;
      this.reviewTarget = null;
      this.waitingStep = null;
      this.artifact = null;
      this.cancelPending = false;
      if (this.busy) {
        this.pending = true;
        return;
      }
      if (id) this.request(() => this.read());
    } else this.schedule();
  }
  select(e) {
    const id = e.currentTarget.dataset.id;
    this.linked = null;
    this.choose(id);
    this[NavigationMixin.Navigate]({
      type: "standard__navItemPage",
      attributes: { apiName: "Run_Monitoring" },
      state: { c__runId: id }
    });
  }
  filter(e) {
    this.filters = { ...this.filters, [e.target.name]: e.target.value };
  }
  search() {
    this.applied = { ...this.filters };
    this.cursors = [{}];
    this.request(() => this.list());
  }
  next() {
    const r = this.rows[this.rows.length - 1];
    this.cursors.push({
      beforeId: r.Id,
      beforeTime:
        this.applied.sort === "Started" ? r.Started_At__c : r.CreatedDate
    });
    this.request(() => this.list());
  }
  previous() {
    this.cursors.pop();
    this.request(() => this.list());
  }
  traceText(raw) {
    if (!raw) return "";
    try {
      const t = JSON.parse(raw);
      return [
        `${t.phase} · Model rounds ${t.rounds} · Tool calls ${t.calls} · Retries ${t.retries} · Tokens ${t.tokens}`,
        ...t.events
      ].join("\n");
    } catch {
      return "Trace unavailable.";
    }
  }
  inspectStep(e) {
    if (this.busy) return undefined;
    this.linked = null;
    const id = e.currentTarget.dataset.step;
    const item = this.groups.flatMap((g) => g.items).find((a) => a.Id === id);
    return this.request(() => this.loadAttempt(item));
  }
  async loadAttempt(item) {
    const runId = this.runId;
    if (item.Node_Type__c === "approval") {
      this.showReview(item);
      return;
    }
    const data = await inspect({ runId, stepId: item.Id });
    const ci =
      item.Node_Type__c === "runAutomatedTests"
        ? await this.getCI(runId, item.Id, false)
        : null;
    const pull =
      item.Node_Type__c === "createPullRequest" &&
      item.Status__c === "Completed"
        ? JSON.parse(
            await pullStatus({ runId, stepId: item.Id, refresh: false })
          )
        : null;
    if (runId !== this.runId || this.linked) return;
    this.attempt = item;
    this.reviewTarget = null;
    const debug = this.run?.debugging;
    this.artifact = {
      ...data,
      implementation: debug?.history?.find(
        (entry) => entry.gateStep === item.Id || entry.sourceStep === item.Id
      ),
      ci,
      publicationResultUrl: data.publicationResult
        ? "/sfc/servlet.shepherd/version/download/" +
          encodeURIComponent(data.publicationResult)
        : null,
      staticOutput: item.Node_Type__c === "agent",
      evidence: evidence(data.toolTrace),
      pull,
      trace: this.traceText(data.toolTrace)
    };
  }
  get unmerged() {
    return ["Draft", "Open"].includes(this.artifact?.pull?.status);
  }
  async getCI(runId, stepId, refresh) {
    const raw = await testStatus({ runId, stepId, refresh });
    const r = raw ? JSON.parse(raw) : { phase: "Awaiting first checkpoint" };
    // Only show a complete Node JUnit summary. Never infer success from XML.
    for (const op of r.execution?.validation?.operations || []) {
      if (!op.junit) continue;
      const counts =
        /<!-- tests (\d+) -->\s*<!-- suites \d+ -->\s*<!-- pass (\d+) -->\s*<!-- fail (\d+) -->\s*<!-- cancelled (\d+) -->\s*<!-- skipped (\d+) -->\s*<!-- todo (\d+) -->\s*<!-- duration_ms [\d.]+ -->\s*<\/testsuites>\s*$/.exec(
          op.junit
        );
      if (
        counts &&
        Number(counts[1]) ===
          counts.slice(2).reduce((sum, count) => sum + Number(count), 0)
      )
        op.reported = `Reported tests ${counts[1]} · Passed ${counts[2]} · Failed ${counts[3]} · Cancelled ${counts[4]} · Skipped ${counts[5]} · Todo ${counts[6]}`;
    }
    return {
      ...r,
      execution: r.execution || {},
      artifacts: r.artifacts || [],
      mode: r.mode,
      summary: (r.failures || []).join(" / "),
      jobs: (r.jobs || []).map((j) => ({
        ...j,
        details: (j.steps || [])
          .map((s) => s.name + " - " + (s.conclusion || s.status))
          .join(", ")
      }))
    };
  }
  refreshCI() {
    const runId = this.runId,
      stepId = this.attempt.Id;
    return this.request(async () => {
      const ci = await this.getCI(runId, stepId, true);
      if (this.runId === runId && this.attempt?.Id === stepId)
        this.artifact = { ...this.artifact, ci };
    });
  }
  retryPublicationPull() {
    const runId = this.runId,
      stepId = this.attempt.Id;
    return this.request(async () => {
      if (
        !(await Confirm.open({
          label: "Retry pull request",
          message:
            "Recheck GitHub and reuse the approved publication? This may open a pull request if the previous request was denied."
        }))
      )
        return;
      if (this.runId !== runId || this.attempt?.Id !== stepId) return;
      await retryPull({ runId, stepId });
      if (this.runId === runId) {
        this.artifact = null;
        this.attempt = null;
        await this.read();
      }
    });
  }
  refreshPull() {
    const runId = this.runId,
      stepId = this.attempt.Id;
    return this.request(async () => {
      const pull = JSON.parse(
        await pullStatus({ runId, stepId, refresh: true })
      );
      if (this.runId === runId && this.attempt?.Id === stepId)
        this.artifact = { ...this.artifact, pull };
    });
  }
  openFile(e) {
    this[NavigationMixin.Navigate]({
      type: "standard__namedPage",
      attributes: { pageName: "filePreview" },
      state: { selectedRecordId: e.currentTarget.dataset.file }
    });
  }
  async copy(e) {
    try {
      await navigator.clipboard.writeText(
        this.artifact[e.currentTarget.dataset.key]
      );
      this.dispatchEvent(
        new ShowToastEvent({ title: "Copied", variant: "success" })
      );
    } catch {
      this.error = "Clipboard unavailable. Select the text to copy it.";
    }
  }
  cancelRun() {
    if (this.cancelDisabled) return undefined;
    return this.request(async () => {
      const runId = this.runId;
      if (
        !(await Confirm.open({
          label: "Cancel workflow?",
          message:
            "An in-flight external call may still complete and incur charges. Its late result cannot advance a cancelled workflow."
        })) ||
        this.runId !== runId
      )
        return;
      this.cancelPending = true;
      try {
        await cancel({ runId });
      } catch (e) {
        this.cancelPending = false;
        throw e;
      }
      if (runId === this.runId) {
        await this.read();
        await this.list();
        await this.summary();
      }
    });
  }
}
