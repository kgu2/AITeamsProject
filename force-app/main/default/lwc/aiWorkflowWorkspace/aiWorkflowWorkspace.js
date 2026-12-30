import { LightningElement } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import Confirm from "lightning/confirm";
import workspace from "@salesforce/apex/AIWorkflowController.workspace";
import editor from "@salesforce/apex/AIWorkflowController.editor";
import saveDraft from "@salesforce/apex/AIWorkflowController.saveDraft";
import validateDefinition from "@salesforce/apex/AIWorkflowController.validateDefinition";
import publishReviewed from "@salesforce/apex/AIWorkflowController.publishReviewed";
import createDraftVersion from "@salesforce/apex/AIWorkflowController.createDraftVersion";
import archiveWorkflow from "@salesforce/apex/AIWorkflowController.archiveWorkflow";
import {
  blank,
  createNode,
  format,
  names,
  read,
  references,
  replaceNode
} from "./definition";
const confirm = (label, message) => Confirm.open({ label, message });
export default class AiWorkflowWorkspace extends LightningElement {
  catalog = { workflows: [], agents: [] };
  query = "";
  status = "";
  showArchived = false;
  record;
  revision;
  editable = false;
  graph = blank();
  raw = "";
  rawDirty = false;
  dirtyBeforeJson = false;
  dirty = false;
  busy = false;
  index = 0;
  view = "settings";
  error = "";
  result;
  addType = "start";
  types = Object.keys(names);
  typeOptions = this.types.map((value) => ({
    value,
    label:
      value === "runAutomatedTests"
        ? "Run Automated Tests"
        : value === "publishChanges"
          ? "Publish Approved Changes"
          : value === "createPullRequest"
            ? "Create Pull Request"
            : value === "approval"
              ? "Human Approval"
              : value
  }));
  renderedCallback() {
    // Native textareas and selects use their live value, not a value attribute.
    const area = this.template.querySelector("textarea");
    if (area) {
      const value = this.jsonView ? this.raw : this.record.Description__c || "";
      if (area.value !== value) area.value = value;
    }
    const filter = this.template.querySelector(".filters select");
    if (filter) filter.value = this.status;
    const picker = this.template.querySelector('[name="newType"]');
    if (picker) picker.value = this.addType;
  }
  connectedCallback() {
    this.run(() => this.load());
    window.addEventListener("beforeunload", this.warn);
  }
  disconnectedCallback() {
    window.removeEventListener("beforeunload", this.warn);
  }
  warn = (e) => {
    if (this.dirty) {
      e.preventDefault();
      e.returnValue = "";
    }
  };
  async run(task) {
    if (this.busy) return;
    this.busy = true;
    this.error = "";
    try {
      await task();
    } catch (e) {
      this.error =
        e.body?.message || e.message || "Unable to complete this action.";
    } finally {
      this.busy = false;
    }
  }
  notify(title) {
    this.dispatchEvent(new ShowToastEvent({ title, variant: "success" }));
  }
  async load(id) {
    const data = await workspace();
    this.catalog = data;
    if (id) await this.selectId(id);
  }
  async selectId(workflowId) {
    const data = await editor({ workflowId });
    this.record = data.record;
    this.editable = data.editable;
    this.revision = data.revision;
    this.reset();
    try {
      this.graph = read(this.record.Definition_JSON__c || format(blank()));
      this.raw = format(this.graph);
    } catch (e) {
      this.view = "json";
      this.raw = this.record.Definition_JSON__c || "";
      this.rawDirty = true;
      this.error = e.message;
    }
  }
  reset() {
    this.addType = "start";
    this.dirtyBeforeJson = false;
    this.graph = blank();
    this.index = 0;
    this.view = "settings";
    this.result = null;
    this.error = "";
    this.dirty = false;
    this.rawDirty = false;
    this.raw = "";
  }
  get rows() {
    const q = this.query.toLowerCase().trim();
    return this.catalog.workflows
      .filter(
        (w) =>
          (this.showArchived || w.Status__c !== "Archived") &&
          (!this.status || w.Status__c === this.status) &&
          [w.Name, w.Workflow_Key__c, w.Developer_Key__c].some((s) =>
            s?.toLowerCase().includes(q)
          )
      )
      .map((w) => ({ ...w, selected: w.Id === this.record?.Id }));
  }
  get locked() {
    return !this.editable || this.record?.Status__c !== "Draft";
  }
  get frozen() {
    return this.busy || this.locked;
  }
  get noCreate() {
    return this.busy || !this.catalog.createable;
  }
  get noSave() {
    return this.frozen || !this.dirty;
  }
  get draft() {
    return this.record?.Status__c === "Draft";
  }
  get published() {
    return this.record?.Status__c === "Published";
  }
  get noPublish() {
    return (
      this.frozen || !this.record?.Id || this.dirty || !this.catalog.manager
    );
  }
  get noClone() {
    return (
      this.noCreate || !this.catalog.manager || !this.record?.Id || this.dirty
    );
  }
  get noArchive() {
    return this.busy || !this.catalog.manager || !this.editable;
  }
  get keyLocked() {
    return !!this.record?.Id || this.frozen;
  }
  get settings() {
    return this.view === "settings";
  }
  get nodesView() {
    return this.view === "nodes";
  }
  get jsonView() {
    return this.view === "json";
  }
  get preview() {
    return this.view === "preview";
  }
  get selected() {
    return this.graph.nodes[this.index];
  }
  get edges() {
    return Object.hasOwn(names, this.selected?.type)
      ? this.selected.type === "runAutomatedTests" &&
        this.selected.config?.analyzeFailure
        ? ["success", "failure"]
        : names[this.selected.type]
      : [];
  }
  get nodes() {
    const ids = new Set(this.graph.nodes.map((n) => n.id));
    return this.graph.nodes.map((n, i) => ({
      ...n,
      approval: n.type === "approval",
      typeLabel:
        this.typeOptions.find((o) => o.value === n.type)?.label || n.type,
      selected: i === this.index,
      idx: i,
      entry: n.id === this.graph.startNode,
      links: Object.entries(n.transitions || {}).map(([key, target]) => ({
        key,
        target,
        broken: !ids.has(target),
        failure: key === "failure"
      }))
    }));
  }
  get issues() {
    return ["errors", "warnings"].flatMap((group) =>
      (this.result?.[group] || []).map((item, i) => ({
        ...item,
        key: group + i,
        kind: group === "errors" ? "Error" : "Warning",
        found: this.graph.nodes.some((n) => n.id === item.nodeId)
      }))
    );
  }
  search(e) {
    this.query = e.target.value;
  }
  filter(e) {
    this.status = e.target.value;
    if (this.status === "Archived") this.showArchived = true;
  }
  toggleArchived(e) {
    this.showArchived = e.target.checked;
    if (!this.showArchived && this.status === "Archived") this.status = "";
  }
  async discard() {
    return (
      !this.dirty ||
      confirm("Discard unsaved changes?", "Your edits will be replaced.")
    );
  }
  newWorkflow() {
    this.run(async () => {
      if (!(await this.discard())) return;
      this.reset();
      this.editable = true;
      this.revision = null;
      this.record = {
        Name: "",
        Workflow_Key__c: "",
        Description__c: "",
        Status__c: "Draft",
        Version__c: 1,
        Is_Active__c: false,
        Max_Steps__c: 20,
        Max_Retries__c: 2
      };
      this.dirty = true;
    });
  }
  select(e) {
    const id = e.currentTarget.dataset.id;
    if (id === this.record?.Id) return;
    this.run(async () => {
      if (await this.discard()) await this.selectId(id);
    });
  }
  refresh() {
    this.run(async () => {
      if (!(await this.discard())) return;
      await this.load(this.record?.Id);
      if (!this.record?.Id) {
        this.reset();
        this.record = null;
      }
    });
  }
  changed() {
    this.dirty = true;
    this.result = null;
    this.error = "";
  }
  setting(e) {
    this.record = {
      ...this.record,
      [e.target.name]:
        e.target.type === "number"
          ? e.target.value === ""
            ? null
            : Number(e.target.value)
          : e.target.value
    };
    this.changed();
  }
  setView(e) {
    const view = e.currentTarget.dataset.view;
    if (view === this.view) return;
    if (!this.apply()) return;
    if (view === "json") this.raw = format(this.graph);
    this.view = view;
  }
  editRaw(e) {
    if (!this.rawDirty) this.dirtyBeforeJson = this.dirty;
    this.raw = e.target.value;
    this.rawDirty = true;
    this.changed();
  }
  apply() {
    if (!this.rawDirty) return true;
    try {
      const parsed = read(this.raw);
      this.graph = parsed;
      this.rawDirty = false;
      this.raw = format(parsed);
      this.index = 0;
      this.error = "";
      return true;
    } catch (e) {
      this.error = "JSON not applied. " + e.message;
      return false;
    }
  }
  async restore() {
    if (
      await confirm(
        "Revert JSON edits?",
        "Return to the last applied definition?"
      )
    ) {
      this.raw = format(this.graph);
      this.rawDirty = false;
      this.dirty = this.dirtyBeforeJson;
      this.result = null;
      this.error = "";
    }
  }
  async copy() {
    try {
      await navigator.clipboard.writeText(this.raw);
      this.notify("Workflow JSON copied");
    } catch {
      const area = this.template.querySelector("textarea.code");
      area.focus();
      area.select();
      this.error = "JSON selected. Use Ctrl+C or Command+C to copy.";
    }
  }
  chooseType(e) {
    this.addType = e.target.value;
  }
  add() {
    const node = createNode(this.addType, this.graph.nodes);
    this.index = this.graph.nodes.length;
    this.graph = {
      ...this.graph,
      nodes: [...this.graph.nodes, node],
      startNode: this.graph.startNode || (node.type === "start" ? node.id : "")
    };
    this.changed();
  }
  focusNode(e) {
    const id = e.currentTarget.dataset.node;
    if (!this.apply()) return;
    this.index = id
      ? this.graph.nodes.findIndex((n) => n.id === id)
      : Number(e.currentTarget.dataset.index);
    this.view = "nodes";
    this.error = "";
  }
  editNode(e) {
    try {
      this.graph = replaceNode(this.graph, this.index, e.detail);
      this.changed();
    } catch (err) {
      this.error = err.message;
    }
  }
  async remove() {
    const id = this.selected.id;
    const refs = references(this.graph, id);
    if (refs.length) {
      this.error =
        "Update links, revision targets or decision paths on " +
        refs.map((n) => n.id).join(", ") +
        " before removing " +
        id +
        ".";
      return;
    }
    if (!(await confirm("Remove node?", "Remove " + id + " from the draft?")))
      return;
    this.graph = {
      ...this.graph,
      nodes: this.graph.nodes.filter((n) => n.id !== id),
      startNode: this.graph.startNode === id ? "" : this.graph.startNode
    };
    this.index = 0;
    this.changed();
  }
  source() {
    return this.rawDirty ? this.raw : JSON.stringify(this.graph);
  }
  save() {
    if (!this.apply()) return;
    const {
      Id,
      Name,
      Workflow_Key__c,
      Description__c,
      Max_Steps__c,
      Max_Retries__c
    } = this.record;
    if (
      !Name?.trim() ||
      !/^[A-Za-z0-9_]{1,142}$/.test(Workflow_Key__c) ||
      !Number.isInteger(Max_Steps__c) ||
      Max_Steps__c < 1 ||
      Max_Steps__c > 999999 ||
      !Number.isInteger(Max_Retries__c) ||
      Max_Retries__c < 0 ||
      Max_Retries__c > 998
    ) {
      this.error =
        "Check the workflow name, family key, steps (1–999999) and retries (0–998).";
      this.view = "settings";
      return;
    }
    this.run(async () => {
      const id = await saveDraft({
        draft: {
          Id,
          Name,
          Workflow_Key__c,
          Description__c,
          Max_Steps__c,
          Max_Retries__c,
          Definition_JSON__c: this.source()
        },
        expected: this.revision
      });
      this.query = "";
      this.status = "";
      this.dirty = false;
      await this.load(id);
      this.notify("Draft saved");
    });
  }
  validate() {
    // Still send malformed input to Apex so the parser can report its own diagnostics.
    if (this.rawDirty) this.apply();
    this.run(async () => {
      this.result = await validateDefinition({
        source: this.source(),
        steps: this.record.Max_Steps__c,
        retries: this.record.Max_Retries__c
      });
    });
  }
  lifecycle(e) {
    const action = e.currentTarget.dataset.action;
    this.run(async () => {
      let workflowId = this.record.Id;
      if (action === "publish") {
        if (
          !(await confirm(
            "Publish workflow?",
            "This version will become read-only and replace any active version for new runs."
          ))
        )
          return;
        this.result = await publishReviewed({
          workflowId,
          expected: this.revision
        });
        if (!this.result.isValid) return;
      } else if (action === "archive") {
        if (
          !(await confirm(
            "Archive workflow?",
            "New runs cannot use this version. Existing runs retain their snapshots."
          ))
        )
          return;
        await archiveWorkflow({ workflowId });
      } else workflowId = await createDraftVersion({ workflowId });
      this.query = "";
      this.status = "";
      await this.load(workflowId);
      this.notify(
        action === "clone"
          ? "Draft version created"
          : action === "archive"
            ? "Workflow archived"
            : "Workflow published"
      );
    });
  }
}
