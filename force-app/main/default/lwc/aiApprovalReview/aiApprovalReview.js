import { LightningElement, api } from "lwc";
import Confirm from "lightning/confirm";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import publication from "@salesforce/apex/AIApprovalController.publication";
import publishChanges from "@salesforce/apex/AIApprovalController.publishChanges";
import review from "@salesforce/apex/AIApprovalController.review";
import deliverable from "@salesforce/apex/AIApprovalController.deliverable";
import decide from "@salesforce/apex/AIApprovalController.decide";

function display(value) {
  if (!value || !["[", "{"].includes(value.trimStart()[0])) return value;
  try {
    return JSON.stringify(JSON.parse(value), null, 2);
  } catch {
    return value;
  }
}

const GATES = {
  application: "Implementation applied",
  validation: "Developer validation",
  qa: "Independent QA",
  review: "Code review",
  design: "Design approval",
  advisory: "Advisory review"
};
// Prepare recorded evidence for display. Nothing here decides readiness.
function readable(evidence) {
  if (!evidence) return null;
  const gates = (evidence.gates || []).map((g) => ({
    ...g,
    name: `${GATES[g.kind] || g.kind} · ${g.label}`,
    blocked: g.status === "Blocked"
  }));
  const reviews = (evidence.reviews || []).map((r, i) => ({
    key: i,
    summary: r.summary,
    recommendation:
      r.recommendation === "APPROVE" ? "Approved" : "Changes requested",
    findings: (r.findings || []).map((x, n) => ({
      key: n,
      text: `${x.blocking ? "Blocking" : "Not blocking"} · ${x.severity} · ${
        x.file ? x.file + " · " : ""
      }${x.issue}`,
      recommendation: x.recommendation
    }))
  }));
  return {
    ...evidence,
    gates,
    reviews,
    checks: evidence.checks || [],
    limitations: evidence.limitations || [],
    cases: (evidence.cases || []).map((t) => ({
      ...t,
      title: `${t.criterion} · ${t.id} · ${t.status}`
    })),
    status: evidence.ready
      ? gates.some((g) => g.status === "Later")
        ? "Ready to approve. Later checks are required before publication."
        : "Ready to approve"
      : evidence.gates
        ? "Not ready to approve"
        : "Checked when you decide"
  };
}

export default class AiApprovalReview extends LightningElement {
  checkingPublication = false;
  get approveDisabled() {
    return (
      this.disabled ||
      this.checkingPublication ||
      !!this.gitError ||
      !!this.publicationData?.problem
    );
  }
  publicationData;
  gitError;
  async refreshGit() {
    const approvalId = this.row?.Id;
    if (!approvalId) return;
    this.gitError = "";
    this.checkingPublication = true;
    try {
      const raw = await publication({ approvalId });
      if (approvalId !== this.row?.Id || !raw) return;
      const data = JSON.parse(raw);
      const proposal = data.artifact?.proposal;
      const files = (proposal?.files || []).map((f) => ({
        ...f,
        original: data.artifact.evidence.originals[f.path]
      }));
      this.publicationData = {
        ...data,
        evidence: readable(data.evidence),
        proposal,
        files,
        count: files.length,
        open:
          this.row.Status__c === "Approved" &&
          !data.state.workflowNotice &&
          !data.state.cancelled &&
          data.state.phase !== "Verified",
        verified: data.state.phase === "Verified"
      };
    } catch {
      if (approvalId === this.row?.Id)
        this.gitError = "Publication details unavailable. Refresh the review.";
    } finally {
      if (approvalId === this.row?.Id) this.checkingPublication = false;
    }
  }
  async publish(event) {
    const cancel = event.target.dataset.action === "stop";
    const approvalId = this.row.Id;
    if (
      !(await Confirm.open({
        label: "GitHub",
        message: cancel
          ? "Stop future writes? In-flight requests may finish."
          : "Publish this exact approved version to its feature branch?"
      })) ||
      approvalId !== this.row?.Id
    )
      return;
    this.saving = true;
    try {
      await publishChanges({ approvalId, cancel });
      await this.refreshGit();
    } catch (e) {
      this.gitError = e.body?.message || "Publication unavailable.";
    } finally {
      this.saving = false;
    }
  }
  selection;
  data;
  category;
  get targetOptions() {
    return (this.data?.targets || []).map((t) => ({
      value: t.category,
      label: `${t.agent} (${t.node}) · ${
        { implementation: "Implementation", design: "Design" }[t.category] ||
        "Requirement"
      }`
    }));
  }
  get choosing() {
    return this.canRevise && this.targetOptions.length > 0;
  }
  // The first configured target is this gate's default.
  get selectedCategory() {
    return this.category || this.targetOptions[0]?.value;
  }
  get revisionAgent() {
    return (
      this.data?.targets?.find((t) => t.category === this.selectedCategory)
        ?.agent || this.data?.targetAgent
    );
  }
  get reapproval() {
    return this.choosing && this.selectedCategory !== "implementation";
  }
  chooseTarget(event) {
    this.category = event.detail.value;
  }
  sources = [];
  sourceId;
  output;
  comments = "";
  error;
  outputError;
  feedbackError;
  loading = false;
  reading = false;
  saving = false;
  generation = 0;
  preview = 0;
  connection = 0;

  disconnectedCallback() {
    // Invalidate confirmations even if this instance is later reattached.
    this.connection++;
  }

  @api get target() {
    return this.selection;
  }
  set target(value) {
    const changed = this.selection?.stepId !== value?.stepId;
    const updated = this.selection?.status !== value?.status;
    this.selection = value;
    if (changed) {
      this.category = null;
      this.comments = "";
      this.feedbackError = "";
      this.sourceId = null;
      this.saving = false;
    }
    if (changed || updated) this.load();
  }
  get row() {
    return this.data?.approval;
  }
  get allowed() {
    return (
      this.data?.canDecide &&
      this.row?.Status__c === "Pending" &&
      this.selection?.status === "Waiting for Approval"
    );
  }
  get revisionEnabled() {
    return this.data?.maxRevisions > 0;
  }
  get canRevise() {
    return this.allowed && this.data?.remainingRevisions > 0;
  }
  get reviewingTarget() {
    return this.data?.targetStepId && this.sourceId === this.data.targetStepId;
  }
  get feedbackHint() {
    if (this.allowed && this.data?.escalation?.question)
      return "Required for every decision. Answer the reported blocker.";
    return this.canRevise
      ? "Required for rejection or changes"
      : "Required for rejection";
  }
  get disabled() {
    return this.saving || this.loading || this.reading;
  }
  get hasSources() {
    return this.sources.length > 0;
  }
  get summary() {
    try {
      return JSON.parse(this.row?.Context_JSON__c || "{}")?.summary;
    } catch {
      return null;
    }
  }
  async load() {
    const generation = ++this.generation;
    const stepId = this.selection?.stepId;
    this.preview++;
    this.data = null;
    this.output = null;
    this.outputError = "";
    this.error = "";
    this.reading = false;
    this.loading = !!stepId;
    if (!stepId) return;
    try {
      const response = await review({ stepId });
      if (generation !== this.generation) return;
      this.data = response;
      this.publicationData = null;
      this.gitError = "";
      this.refreshGit();
      this.sources = (response?.sources || []).map((s) => ({
        value: s.Id,
        label:
          s.Sequence__c +
          ". " +
          s.Node_Key__c +
          " · Attempt " +
          s.Attempt_Number__c,
        completed: s.Completed_At__c
      }));
      if (this.hasSources) {
        const selected = this.sources.find((s) => s.value === this.sourceId);
        const target = this.sources.find(
          (s) => s.value === response.targetStepId
        );
        this.loadSource(
          selected?.value || target?.value || this.sources[0].value
        );
      }
    } catch (e) {
      if (generation === this.generation)
        this.error = e.body?.message || "Unable to load this review.";
    } finally {
      if (generation === this.generation) this.loading = false;
    }
  }
  changeSource(event) {
    this.loadSource(event.detail.value);
  }
  async loadSource(sourceId) {
    const preview = ++this.preview;
    this.sourceId = sourceId;
    this.output = null;
    this.outputError = "";
    this.reading = true;
    try {
      const result = await deliverable({
        stepId: this.selection.stepId,
        approvalId: this.row.Id,
        sourceId
      });
      if (preview !== this.preview) return;
      this.output = {
        ...result,
        text: display(result?.body),
        completed: this.sources.find((s) => s.value === sourceId)?.completed,
        url: result?.versionId
          ? "/sfc/servlet.shepherd/version/download/" +
            encodeURIComponent(result.versionId)
          : null
      };
    } catch (e) {
      if (preview === this.preview)
        this.outputError =
          e.body?.message || "Unable to load this deliverable.";
    } finally {
      if (preview === this.preview) this.reading = false;
    }
  }
  edit(event) {
    this.comments = event.target.value;
    this.feedbackError = "";
  }
  toast(title, message, variant) {
    this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
  }
  async submit(event) {
    const action = event.currentTarget.dataset.action;
    if (
      !this.allowed ||
      this.disabled ||
      !["approve", "reject", "requestChanges"].includes(action) ||
      (action === "requestChanges" && !this.canRevise)
    )
      return;
    const reject = action === "reject";
    const comments = this.comments.trim();
    const revise = action === "requestChanges";
    const answer = action === "approve" && this.data.escalation?.question;
    if ((reject || revise || answer) && !comments) {
      this.feedbackError = answer
        ? "Answer the reported blocker before approving."
        : revise
          ? "Describe the changes the agent should make."
          : "Enter a reason before rejecting this workflow.";
      this.template.querySelector("lightning-textarea").focus();
      return;
    }
    const stepId = this.selection.stepId;
    const approvalId = this.row.Id;
    const generation = this.generation;
    const connection = this.connection;
    // The server rejects an approval if this is no longer the saved identity.
    const identity =
      action === "approve" ? this.publicationData?.state.identity : null;
    const target =
      revise && this.choosing ? { category: this.selectedCategory } : {};
    this.saving = true;
    this.feedbackError = "";
    let sent = false;
    try {
      const confirmed = await Confirm.open({
        label: revise
          ? "Request changes?"
          : reject
            ? "Reject this workflow?"
            : "Approve this step?",
        message: revise
          ? `The workflow will send your feedback to ${this.revisionAgent}, rerun that agent and any following steps, then return for another approval. This may incur provider charges.`
          : reject
            ? "Rejection terminates workflow execution. No downstream steps will run."
            : this.publicationData
              ? `Approve implementation ${this.publicationData.state.attempt || ""} (change set ${this.publicationData.state.version}) for ${this.publicationData.state.branch}? ${this.publicationData.state.workflowNotice || "Publishing requires a separate action."}`
              : "Approval resumes workflow execution. Downstream steps may take time and incur provider charges."
      });
      if (!confirmed || connection !== this.connection) return;
      if (generation !== this.generation || !this.allowed) {
        this.toast(
          "Review changed",
          "No decision was sent. Refresh and check the current approval.",
          "warning"
        );
        return;
      }
      sent = true;
      await decide({
        stepId,
        approvalId,
        action,
        comments,
        ...target,
        ...(identity ? { identity } : {})
      });
      if (this.selection?.stepId === stepId) this.comments = "";
      this.toast(
        revise
          ? "Changes requested"
          : reject
            ? "Workflow rejected"
            : "Approval recorded",
        revise
          ? "Revision accepted. Follow the new attempt in the timeline."
          : reject
            ? "Workflow execution has ended."
            : "Continuation accepted. Check the timeline for progress.",
        "success"
      );
    } catch (e) {
      const message =
        e.body?.message ||
        "Could not confirm the decision. Refresh before retrying.";
      if (this.selection?.stepId === stepId) this.feedbackError = message;
      this.toast("Approval review", message, "error");
    } finally {
      if (sent && connection === this.connection) {
        if (generation === this.generation) this.load();
        this.dispatchEvent(
          new CustomEvent("reviewchange", { detail: { stepId } })
        );
      }
      if (this.selection?.stepId === stepId) this.saving = false;
    }
  }
}
