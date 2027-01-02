import { LightningElement, api } from "lwc";
import Confirm from "lightning/confirm";
import review from "@salesforce/apex/AIApprovalController.review";
import publication from "@salesforce/apex/AIApprovalController.publication";
import deliverable from "@salesforce/apex/AIApprovalController.deliverable";
import decide from "@salesforce/apex/AIApprovalController.decide";
import { openQuestions } from "./questions";
import { findings, objection } from "./verdict";
import { testResult } from "./tests";

const TITLES = {
  Understand: "Did we understand your request?",
  Design: "Approve the design"
};
const SENT = {
  approve: "Approved. The next step is starting.",
  requestChanges: "Your changes were sent. A new version is coming.",
  reject: "This build was rejected and has ended."
};

export default class AiBuildApproval extends LightningElement {
  @api phase;
  // Titles of finished steps, by step ID.
  @api results = [];
  step;
  data;
  publicationData;
  document;
  others = [];
  loading = false;
  saving = false;
  error;
  feedbackError;
  mode;
  comments = "";
  category;
  generation = 0;

  @api get stepId() {
    return this.step;
  }
  set stepId(value) {
    if (value === this.step) return;
    this.step = value;
    this.mode = null;
    this.comments = "";
    this.category = null;
    this.feedbackError = null;
    this.saving = false;
    this.load();
  }
  disconnectedCallback() {
    this.generation++;
  }

  async load() {
    const generation = ++this.generation;
    const stepId = this.step;
    this.data = null;
    this.publicationData = null;
    this.document = null;
    this.others = [];
    this.error = null;
    this.loading = !!stepId;
    if (!stepId) return;
    try {
      const data = await review({ stepId });
      if (generation !== this.generation) return;
      if (!data) throw new Error();
      const sources = data.sources || [];
      const main =
        sources.find((s) => s.Id === data.targetStepId) || sources[0];
      const related = sources.filter((s) => s.Id !== main?.Id);
      const [raw, output, reviews] = await Promise.all([
        publication({ approvalId: data.approval.Id }),
        main ? this.read(stepId, data, main.Id) : null,
        // Read before the decision, so a warning is never missed.
        Promise.all(
          related.map((s) =>
            this.read(stepId, data, s.Id).then(
              (body) => ({ body: body || "" }),
              () => ({ failed: "Could not be loaded. Select it again." })
            )
          )
        )
      ]);
      if (generation !== this.generation) return;
      this.publicationData = raw ? JSON.parse(raw) : null;
      this.document = this.publicationData?.artifact
        ? JSON.stringify(this.publicationData.artifact)
        : output;
      this.others = related.map((s, i) => ({
        ...reviews[i],
        id: s.Id,
        title:
          this.results.find((r) => r.stepId === s.Id)?.title ||
          s.Node_Key__c.replace(/_/g, " "),
        open: false
      }));
      this.data = data;
    } catch (e) {
      if (generation === this.generation)
        this.error =
          e.body?.message ||
          "This approval could not be loaded. Nothing was decided.";
    } finally {
      if (generation === this.generation) this.loading = false;
    }
  }
  async read(stepId, data, sourceId) {
    const output = await deliverable({
      stepId,
      approvalId: data.approval.Id,
      sourceId
    });
    return output?.body;
  }
  async toggle(event) {
    const id = event.currentTarget.dataset.id;
    const item = this.others.find((x) => x.id === id);
    const set = (patch) => {
      this.others = this.others.map((x) => {
        return x.id === id ? { ...x, ...patch } : x;
      });
    };
    set({ open: !item.open, failed: null });
    if (item.open || item.body !== undefined) return;
    const generation = this.generation;
    try {
      const body = await this.read(this.step, this.data, id);
      if (generation === this.generation) set({ body: body || "" });
    } catch {
      if (generation === this.generation)
        set({ open: false, failed: "Could not be loaded. Select it again." });
    }
  }

  get state() {
    return this.publicationData?.state;
  }
  get correcting() {
    return !!this.state?.correctionAttempt;
  }
  get hasOthers() {
    return this.others.length > 0;
  }
  get isCode() {
    return !!this.publicationData?.artifact;
  }
  get title() {
    if (this.isCode)
      return this.state?.correctionAttempt
        ? "Approve the correction"
        : "Approve the code changes";
    return TITLES[this.phase] || "Your approval is needed";
  }
  get canDecide() {
    return this.data?.canDecide;
  }
  get question() {
    return this.data?.escalation?.question;
  }
  get warnings() {
    if (!this.isCode) return [];
    const against = this.others
      .map((o) => ({ ...o, text: objection(o.body) }))
      .filter((o) => o.text);
    const tests = this.tests;
    return tests?.failed
      ? [
          {
            id: "tests",
            title: "Automatic tests",
            text: "Some tests failed. The details are below.",
            body: tests.lines.map((l) => l.text).join("\n")
          },
          ...against
        ]
      : against;
  }
  get warningTitle() {
    return this.warnings.every((w) => w.id === "tests")
      ? "This code did not pass its tests"
      : "The agents advise you not to approve this change";
  }
  // Results of the checks that ran on this code before the approval.
  get tests() {
    const evidence = this.publicationData?.evidence;
    const gate = evidence?.gates?.find((g) => g.kind === "checks");
    return gate ? testResult(gate, evidence.checks || []) : null;
  }
  get warned() {
    return this.warnings.length > 0;
  }
  get unread() {
    return this.isCode && this.others.some((o) => o.failed);
  }
  get openQuestions() {
    return this.isCode ? [] : openQuestions(this.document);
  }
  get asking() {
    return this.canDecide && this.canRevise && this.openQuestions.length > 0;
  }
  get reviseLabel() {
    return this.asking ? "Answer the questions" : "Ask for changes";
  }
  get blocked() {
    return this.publicationData?.problem;
  }
  get gates() {
    return (this.publicationData?.evidence?.gates || [])
      .filter((g) => g.status === "Blocked")
      .map((g) => ({
        key: g.node,
        text: `${g.label}: ${g.detail || "Not ready"}`
      }));
  }
  get notReady() {
    return this.gates.length > 0;
  }
  get proposal() {
    return this.publicationData?.artifact?.proposal;
  }
  get repository() {
    const snap = this.state?.snap;
    return snap ? `${snap.owner}/${snap.repo}` : "";
  }
  get consequence() {
    if (!this.isCode) return "The next step starts after you approve.";
    return (
      this.state?.workflowNotice ||
      "Approval records your decision. Publishing is a separate action in the AgentOps app."
    );
  }
  get approveLabel() {
    if (this.warned)
      return this.state?.workflowNotice
        ? "Approve and publish anyway"
        : "Approve anyway";
    return this.isCode && this.state?.workflowNotice
      ? "Approve and publish"
      : "Approve";
  }
  // The advised action is the main one.
  get reviseFirst() {
    return this.warned && this.canRevise;
  }
  get approveVariant() {
    return this.warned ? "neutral" : "brand";
  }
  get reviseLater() {
    return this.canRevise && !this.reviseFirst;
  }
  get approveDisabled() {
    return this.saving || !!this.blocked;
  }
  get canRevise() {
    return this.data?.remainingRevisions > 0;
  }
  get targets() {
    return (this.data?.targets || []).map((t) => ({
      value: t.category,
      label:
        { implementation: "The code", design: "The design" }[t.category] ||
        "The requirements"
    }));
  }
  get choosing() {
    return this.revising && this.targets.length > 1;
  }
  get selected() {
    return this.category || this.targets[0]?.value;
  }
  get revising() {
    return this.mode === "requestChanges";
  }
  get writing() {
    return !!this.mode;
  }
  get commentLabel() {
    if (this.mode === "approve") return "Your answer";
    if (this.revising)
      return this.asking ? "Your answers" : "What should change?";
    return "Why are you rejecting it?";
  }
  get sendLabel() {
    if (this.mode === "approve") return this.approveLabel;
    if (this.revising) return this.asking ? "Send answers" : "Send changes";
    return "Reject and end this build";
  }
  get sendVariant() {
    return this.mode === "reject" ? "destructive" : "brand";
  }

  choose(event) {
    this.mode = event.currentTarget.dataset.action;
    if (this.revising && this.warned && !this.comments)
      this.comments = this.warnings
        .map((w) => w.title + ":\n" + findings(w.body, 2800))
        .join("\n\n")
        .slice(0, 6000);
    this.feedbackError = null;
  }
  back() {
    this.mode = null;
    this.feedbackError = null;
  }
  edit(event) {
    this.comments = event.target.value;
    this.feedbackError = null;
  }
  chooseTarget(event) {
    this.category = event.detail.value;
  }
  approve() {
    // An open question needs a written answer with the approval.
    if (this.question) {
      this.mode = "approve";
      return undefined;
    }
    return this.send("approve");
  }
  submit() {
    return this.send(this.mode);
  }
  async send(action) {
    if (this.saving || (action === "approve" && this.approveDisabled)) return;
    const comments = this.comments.trim();
    if (!comments && (action !== "approve" || this.question)) {
      this.feedbackError = "Write a short comment first.";
      return;
    }
    const generation = this.generation;
    const stepId = this.step;
    const args = {
      stepId,
      approvalId: this.data.approval.Id,
      action,
      comments
    };
    if (action === "requestChanges" && this.targets.length)
      args.category = this.selected;
    // The server refuses the approval if the reviewed code is no longer current.
    if (action === "approve" && this.state?.identity)
      args.identity = this.state.identity;
    let decided = false;
    this.saving = true;
    this.feedbackError = null;
    try {
      if (action === "approve" && this.isCode) {
        const confirmed = await Confirm.open({
          label: this.approveLabel + "?",
          message: `${this.warned ? this.warningTitle + ". " : ""}You are approving the code shown on this page for ${this.repository}. ${this.consequence}`
        });
        if (!confirmed || generation !== this.generation) return;
      }
      await decide(args);
      // Keep the buttons locked. The page replaces this card when it refreshes.
      decided = true;
      this.dispatchEvent(
        new CustomEvent("decided", { detail: { message: SENT[action] } })
      );
    } catch (e) {
      if (generation === this.generation)
        this.feedbackError =
          e.body?.message ||
          "Your decision could not be confirmed. Refresh before you try again.";
      // The outcome may be unknown, so let the page read the current state.
      this.dispatchEvent(new CustomEvent("decided", { detail: {} }));
    } finally {
      if (generation === this.generation) this.saving = decided;
    }
  }
}
