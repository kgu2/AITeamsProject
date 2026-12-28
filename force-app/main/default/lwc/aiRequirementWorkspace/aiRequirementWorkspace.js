import { LightningElement } from "lwc";
import { NavigationMixin } from "lightning/navigation";
import Confirm from "lightning/confirm";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import catalog from "@salesforce/apex/AIRequirementController.catalog";
import detail from "@salesforce/apex/AIRequirementController.detail";
import search from "@salesforce/apex/AIRequirementController.search";
import launch from "@salesforce/apex/AIRequirementController.launch";
import preview from "@salesforce/apex/AIRequirementController.preview";
import getHistory from "@salesforce/apex/AIRequirementController.history";
import saveDraft from "@salesforce/apex/AIRequirementController.saveDraft";

const options = (values) => values.map((value) => ({ value, label: value }));
const blank = () => ({ Status__c: "Draft", Priority__c: "Medium" });
const all = { value: "", label: "All" };
const none = { value: "", label: "No workflow" };
// Lightning tab switches can destroy a component without unloading the page.
// Keep unsaved text in this page's memory only.
let pendingDraft;
export default class AiRequirementWorkspace extends NavigationMixin(
  LightningElement
) {
  priorities = options(["Low", "Medium", "High", "Critical"]);
  priorityFilters = [all, ...this.priorities];
  statuses = [
    all,
    ...options([
      "Draft",
      "Submitted",
      "In Progress",
      "Rejected",
      "Completed",
      "Failed",
      "Cancelled"
    ])
  ];
  filters = { term: "", priority: "", status: "" };
  rows = [];
  workflows = [none];
  runs = [];
  record = blank();
  revision = null;
  flow;
  busy = false;
  dirty = false;
  error = "";
  newRun;
  get workflowName() {
    return this.record.Workflow__r?.Name || "Selected workflow";
  }
  get readonly() {
    return this.record.Status__c !== "Draft";
  }
  get retry() {
    return (
      ["Failed", "Cancelled"].includes(this.record.Status__c) &&
      this.runs.length > 0
    );
  }
  get disableForm() {
    return this.busy || this.readonly;
  }
  get empty() {
    return !this.rows.length && !this.busy && !this.error;
  }
  get hasRuns() {
    return this.runs.length > 0;
  }
  get title() {
    return this.record.Id ? this.record.Name : "New requirement";
  }
  beforeLeave = (event) => {
    if (this.dirty) {
      event.preventDefault();
      event.returnValue = true;
    }
  };
  connectedCallback() {
    window.addEventListener("beforeunload", this.beforeLeave);
    if (pendingDraft) {
      this.record = pendingDraft.record;
      this.revision = pendingDraft.revision;
      this.dirty = true;
      pendingDraft = undefined;
    }
    this.reload(this.dirty);
  }
  disconnectedCallback() {
    window.removeEventListener("beforeunload", this.beforeLeave);
    if (this.dirty)
      pendingDraft = { record: this.record, revision: this.revision };
  }
  toast(title, message, variant = "success") {
    this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
  }
  async perform(action) {
    if (this.busy) return;
    this.busy = true;
    this.error = "";
    try {
      await action();
    } catch (e) {
      this.error =
        e.body?.message || e.message || "Unable to load requirements.";
      this.toast("Requirements", this.error, "error");
    } finally {
      this.busy = false;
    }
  }
  async list() {
    const records = await search(this.filters);
    this.rows = records.map((q) => ({
      ...q,
      workflow: q.Workflow__r?.Name || "—",
      author: q.Submitted_By__r?.Name || "—",
      latest:
        q.AI_Runs__r?.[0]?.Status__c ||
        q.AI_Runs__r?.records?.[0]?.Status__c ||
        "—"
    }));
  }
  filter(event) {
    this.filters = { ...this.filters, [event.target.name]: event.target.value };
  }
  find() {
    return this.perform(() => this.list());
  }
  discard() {
    return (
      !this.dirty ||
      Confirm.open({
        label: "Unsaved draft",
        message: "Discard your unsaved changes?"
      })
    );
  }
  refresh() {
    return this.reload(false);
  }
  reload(restore) {
    return this.perform(async () => {
      if (!restore && !(await this.discard())) return;
      const data = await catalog();
      this.workflows = [
        none,
        ...data.map((w) => ({
          value: w.Id,
          label: w.Name + " · v" + w.Version__c
        }))
      ];
      await this.list();
      if (restore) {
        this.toast(
          "Unsaved changes restored",
          "Save the draft to keep your changes.",
          "info"
        );
        await this.showPreview();
        return;
      }
      if (this.record.Id) await this.openRecord(this.record.Id);
      else this.accept({ record: blank(), revision: null });
    });
  }
  select(event) {
    const id = event.currentTarget.dataset.id;
    return this.perform(async () => {
      if (!(await this.discard())) return;
      if (id) await this.openRecord(id);
      else this.accept({ record: blank(), revision: null });
    });
  }
  accept(data) {
    this.record = data.record;
    this.revision = data.revision;
    this.dirty = false;
    this.flow = null;
    this.newRun = null;
    this.runs = [];
  }
  async openRecord(recordId) {
    const [data, runs] = await Promise.all([
      detail({ recordId }),
      getHistory({ recordId })
    ]);
    this.accept(data);
    this.runs = runs.map((r) => ({
      ...r,
      version: r.Workflow__r?.Developer_Key__c,
      duration: r.Started_At__c
        ? Math.max(
            0,
            Math.floor(
              ((r.Completed_At__c
                ? Date.parse(r.Completed_At__c)
                : Date.now()) -
                Date.parse(r.Started_At__c)) /
                1000
            )
          ) + " s"
        : "—"
    }));
    await this.showPreview();
  }
  async showPreview() {
    this.flow = null;
    const workflowId = this.record.Workflow__c;
    if (workflowId && this.workflows.some((w) => w.value === workflowId))
      this.flow = await preview({ workflowId });
  }
  get projectLabel() {
    return this.flow?.requiresProject
      ? "AI Project (required to run)"
      : "AI Project (optional)";
  }
  selectProject(event) {
    this.record = { ...this.record, Project__c: event.detail.recordId || null };
    this.dirty = true;
  }
  edit(event) {
    const { name, value } = event.target;
    this.record = { ...this.record, [name]: value || null };
    this.dirty = true;
    if (name === "Workflow__c") this.perform(() => this.showPreview());
  }
  valid(run) {
    const inputs = [...this.template.querySelectorAll("[data-required]")];
    const valid = inputs
      .map((i) => {
        i.setCustomValidity(i.value?.trim() ? "" : "Enter a value.");
        return i.reportValidity();
      })
      .every(Boolean);
    if (run && !this.flow)
      this.error = "Select an available published workflow.";
    if (run && this.flow?.requiresProject && !this.record.Project__c) {
      this.error =
        "Select an AI Project with a verified GitHub connection before submitting this workflow.";
      return false;
    }
    return valid && (!run || !!this.flow);
  }
  async persist() {
    const {
      Id,
      Name,
      Description__c,
      Acceptance_Criteria__c,
      Additional_Context__c,
      Priority__c,
      Project__c,
      Workflow__c
    } = this.record;
    const data = await saveDraft({
      draft: {
        Id,
        Name,
        Description__c,
        Acceptance_Criteria__c,
        Additional_Context__c,
        Priority__c,
        Project__c,
        Workflow__c
      },
      expected: this.revision
    });
    if (pendingDraft?.record === this.record) pendingDraft = undefined;
    this.record = data.record;
    this.revision = data.revision;
    this.dirty = false;
  }
  save() {
    return this.perform(async () => {
      if (!this.valid(false)) return;
      await this.persist();
      this.toast("Draft saved", "No execution started.");
      await this.list();
    });
  }
  submit() {
    return this.perform(async () => {
      const retry = this.retry;
      if (!retry && !this.valid(true)) return;
      if (
        !(await Confirm.open({
          label: "Start execution?",
          message:
            "This locks the requirement and may incur LLM API charges. Check previous provider usage before retrying."
        }))
      )
        return;
      if (!retry && (this.dirty || !this.record.Id)) await this.persist();
      const recordId = this.record.Id;
      const { runId } = await launch({
        recordId,
        expected: this.revision,
        priorRun: retry ? this.runs[0].Id : null
      });
      this.record = { ...this.record, Status__c: "In Progress" };
      this.newRun = runId;
      this.toast("Execution started", runId);
      await this.openRecord(recordId);
      this.newRun = runId;
      await this.list();
    });
  }
  navigate(event) {
    this[NavigationMixin.Navigate]({
      type: "standard__navItemPage",
      attributes: { apiName: "Run_Monitoring" },
      state: { c__runId: event.currentTarget.dataset.run }
    });
  }
}
