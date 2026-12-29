import { LightningElement, wire } from "lwc";
import LightningConfirm from "lightning/confirm";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import { refreshApex } from "@salesforce/apex";
import listAgents from "@salesforce/apex/AgentBuilderController.listAgents";
import listTools from "@salesforce/apex/AgentBuilderController.listTools";
import {
  getRecord,
  createRecord,
  updateRecord,
  notifyRecordUpdateAvailable
} from "lightning/uiRecordApi";
import {
  getObjectInfo,
  getPicklistValuesByRecordType
} from "lightning/uiObjectInfoApi";
import AGENT from "@salesforce/schema/AI_Agent__c";

const sections = [
  [
    "General Information",
    ["Name", "Agent_Key__c", "Description__c", "Agent_Role__c", "Is_Active__c"]
  ],
  [
    "Prompt Configuration",
    ["System_Prompt__c", "User_Prompt_Template__c"],
    "Use {{variableName}} for input. Start with A–Z, a–z or underscore, then use letters, digits or underscores. Names are case-sensitive. Leave the template blank for direct input."
  ],
  [
    "Model Configuration",
    ["Provider__c", "Model__c", "Max_Output_Tokens__c"],
    "Blank model and token limit use the Agent Execution Service defaults."
  ],
  [
    "Output Configuration",
    ["Output_Format__c", "Output_Schema__c"],
    "GitHub Change Set requires a Developer with github_read_file in a workflow. Leave Output Schema empty. Select this node as the change-set source at final approval. Custom JSON schemas are unsupported."
  ]
];
const toolField = "Tool_Configuration__c";
const names = [...sections.flatMap((s) => s[1]), toolField];
const optional = names.map((n) => "AI_Agent__c." + n);
const pageSize = 50;
function message(error) {
  const body = error?.body;
  const output = body?.output;
  const errors = [
    ...Object.values(output?.fieldErrors || {}).flat(),
    ...(output?.errors || [])
  ];
  return (
    errors.map((e) => e.message).join(" ") ||
    body?.message ||
    body?.[0]?.message ||
    "Unable to complete the request. Check your access and try again."
  );
}
export default class AgentBuilder extends LightningElement {
  @wire(listTools) catalog;
  get showTools() {
    return (
      this.info.data.fields[toolField] &&
      (!this.selected || Object.hasOwn(this.original, toolField))
    );
  }
  get toolsLocked() {
    return this.locked || !this.writable(toolField) || !this.catalog.data;
  }
  get selectedTools() {
    try {
      const selected = JSON.parse(this.draft[toolField] || "[]");
      return Array.isArray(selected) ? selected : [];
    } catch {
      return [];
    }
  }
  get toolGroups() {
    const groups = new Map();
    const selected = new Set(this.selectedTools);
    for (const tool of this.catalog.data || []) {
      if (!groups.has(tool.category)) groups.set(tool.category, []);
      groups.get(tool.category).push({
        ...tool,
        checked: selected.has(tool.name),
        disabled: this.toolsLocked || !tool.available,
        policy: tool.requiresApproval
          ? "Approval required"
          : tool.readOnly
            ? "Read only"
            : "Write blocked"
      });
    }
    return Array.from(groups, ([category, tools]) => ({ category, tools }));
  }
  get staleTools() {
    const active = new Set(
      (this.catalog.data || []).filter((t) => t.available).map((t) => t.name)
    );
    return this.catalog.data && this.selectedTools.some((n) => !active.has(n));
  }
  setTools(selected) {
    const namesToSave = this.catalog.data
      .filter((t) => t.available && selected.has(t.name))
      .map((t) => t.name);
    this.draft = {
      ...this.draft,
      [toolField]: namesToSave.length ? JSON.stringify(namesToSave) : null
    };
  }
  removeUnavailable() {
    this.setTools(new Set(this.selectedTools));
  }
  toggleTool(event) {
    const selected = new Set(this.selectedTools);
    if (event.target.checked) selected.add(event.target.name);
    else selected.delete(event.target.name);
    this.setTools(selected);
  }
  search = "";
  afterName = null;
  afterId = null;
  history = [];
  list;
  loading = true;
  selected;
  latest;
  draft = {};
  original = {};
  version;
  saving = false;
  testing = false;
  running = false;
  get busy() {
    return this.running || this.saving;
  }
  get editing() {
    return !this.testing;
  }
  get testLabel() {
    return this.testing ? "Edit Configuration" : "Test Agent";
  }
  get testDisabled() {
    return (
      this.busy ||
      (!this.testing &&
        (!this.ready ||
          !this.selected ||
          this.dirty ||
          !this.original.Is_Active__c))
    );
  }
  get testContext() {
    return {
      id: this.selected,
      version: this.version,
      agent: this.original,
      variables: this.variables
    };
  }
  toggleTest() {
    if (!this.testDisabled) this.testing = !this.testing;
  }
  activity(event) {
    this.running = event.detail;
  }
  error = "";
  @wire(getObjectInfo, { objectApiName: AGENT }) info;
  @wire(getPicklistValuesByRecordType, {
    objectApiName: AGENT,
    recordTypeId: "$info.data.defaultRecordTypeId"
  })
  picks;
  @wire(listAgents, {
    search: "$search",
    afterName: "$afterName",
    afterId: "$afterId"
  })
  agents(result) {
    this.list = result;
    this.loading = !result.data && !result.error;
  }
  get listError() {
    return this.list?.error && message(this.list.error);
  }
  get rows() {
    return (this.list?.data || []).slice(0, pageSize).map((a) => ({
      ...a,
      selected: a.Id === this.selected,
      status: a.Is_Active__c ? "Active" : "Inactive",
      role: a.Agent_Role__c || "No role"
    }));
  }
  get more() {
    return this.list?.data?.length > pageSize;
  }
  find(event) {
    const value = event.target.value.trim();
    if (value !== this.search) {
      this.search = value;
      this.first();
    }
  }
  first() {
    this.history = [];
    this.page(null, null);
  }
  page(name, id) {
    this.loading = true;
    this.afterName = name;
    this.afterId = id;
  }
  next() {
    const last = this.rows[pageSize - 1];
    this.history = [...this.history, [this.afterName, this.afterId]];
    this.page(last.Name, last.Id);
  }
  previous() {
    const prev = this.history[this.history.length - 1];
    this.history = this.history.slice(0, -1);
    this.page(...prev);
  }
  @wire(getRecord, {
    recordId: "$selected",
    fields: ["AI_Agent__c.LastModifiedDate"],
    optionalFields: optional
  })
  record({ data, error }) {
    if (!this.selected) return;
    if (error) {
      this.error = message(error);
      return;
    }
    if (data?.id !== this.selected) return;
    this.latest = data;
    if (!this.dirty && !this.saving) this.load(data);
  }
  load(data) {
    const values = {};
    for (const name of names) {
      if (data.fields[name]) values[name] = data.fields[name].value;
    }
    this.version = data.fields.LastModifiedDate.value;
    this.original = values;
    this.draft = { ...values };
  }
  get dirty() {
    return names.some((n) => this.original[n] !== this.draft[n]);
  }
  get ready() {
    return (
      this.info.data && this.picks.data && (!this.selected || this.version)
    );
  }
  get metadataError() {
    const e = this.info.error || this.picks.error;
    return e && message(e);
  }
  get noCreate() {
    return this.busy || !this.info.data?.createable;
  }
  get locked() {
    return (
      this.saving ||
      !this.info.data?.[this.selected ? "updateable" : "createable"]
    );
  }
  get title() {
    return this.selected
      ? this.original.Name || "Agent configuration"
      : "New Agent";
  }
  get variables() {
    const matches = (this.draft.User_Prompt_Template__c || "").matchAll(
      /\{\{([A-Za-z_][A-Za-z0-9_]*)\}\}/g
    );
    return [...new Set(Array.from(matches, (m) => m[1]))];
  }
  writable(name) {
    const field = this.info.data.fields[name];
    return this.selected
      ? name !== "Agent_Key__c" &&
          field?.updateable &&
          Object.hasOwn(this.original, name)
      : field?.createable;
  }
  get groups() {
    const fields = this.info.data.fields;
    return sections.map(([title, keys, hint]) => ({
      title,
      hint,
      prompts: keys.includes("User_Prompt_Template__c"),
      items: keys
        .filter(
          (n) =>
            fields[n] && (!this.selected || Object.hasOwn(this.original, n))
        )
        .map((name) => {
          const f = fields[name];
          const choices = this.picks.data.picklistFieldValues[name];
          const numeric = name === "Max_Output_Tokens__c";
          const required =
            f.required ||
            name === "Name" ||
            name === "Agent_Key__c" ||
            (this.draft.Is_Active__c &&
              ["Provider__c", "System_Prompt__c"].includes(name));
          return {
            name,
            label: f.label,
            value:
              this.draft[name] ??
              (name === "Output_Format__c" && !this.selected ? "Text" : ""),
            required,
            disabled: this.locked || !this.writable(name),
            length: f.length || undefined,
            area: f.dataType === "TextArea",
            checkbox: name === "Is_Active__c",
            numeric,
            pick: f.dataType === "Picklist",
            options: [
              ...(required ? [] : [{ label: "None", value: "" }]),
              ...(choices?.values || [])
            ],
            pattern: name === "Agent_Key__c" ? "[a-z0-9_]+" : undefined
          };
        })
    }));
  }
  change(event) {
    const { name, value, checked } = event.target;
    this.draft = {
      ...this.draft,
      [name]: name === "Is_Active__c" ? checked : value
    };
  }
  async discard() {
    return (
      !this.dirty ||
      LightningConfirm.open({
        label: "Discard unsaved changes?",
        message: "Your edits will be lost.",
        theme: "warning"
      })
    );
  }
  clear(id) {
    this.testing = false;
    this.running = false;
    this.selected = id;
    this.latest = undefined;
    this.version = undefined;
    this.draft = {};
    this.original = {};
    this.error = "";
  }
  async select(event) {
    const id = event.currentTarget.dataset.id;
    if (id !== this.selected && (await this.discard())) this.clear(id);
  }
  async start() {
    if (await this.discard()) this.clear();
  }
  async clone() {
    if (
      this.dirty &&
      !(await LightningConfirm.open({
        label: "Clone with unsaved edits?",
        message:
          "Your edits will move to an inactive draft. The original agent will stay unchanged."
      }))
    )
      return;
    const values = { ...this.draft, Agent_Key__c: "", Is_Active__c: false };
    this.clear();
    this.draft = values;
  }
  async reset() {
    if (!(await this.discard())) return;
    const id = this.selected;
    if (!id) {
      this.clear();
      return;
    }
    this.error = "";
    this.draft = { ...this.original };
    if (this.latest) this.load(this.latest);
    try {
      await notifyRecordUpdateAvailable([{ recordId: id }]);
    } catch (e) {
      this.error = message(e);
    }
  }
  async save() {
    if (this.locked || !this.ready) return;
    this.error = "";
    const controls = this.template.querySelectorAll("[data-field]");
    if ([...controls].map((c) => c.reportValidity()).includes(false)) {
      this.error = "Correct the highlighted fields before saving.";
      return;
    }
    const fields = {};
    for (const name of names) {
      if (!this.writable(name) || this.draft[name] === this.original[name])
        continue;
      const value = this.draft[name];
      fields[name] =
        value === "" || value == null
          ? null
          : name === "Max_Output_Tokens__c"
            ? Number(value)
            : value;
    }
    if (!Object.keys(fields).length) {
      this.error = "Make a change before saving.";
      return;
    }
    this.saving = true;
    try {
      if (this.selected) {
        await updateRecord(
          { fields: { ...fields, Id: this.selected } },
          { ifUnmodifiedSince: this.version }
        );
        this.original = { ...this.draft };
        if (this.latest?.fields.LastModifiedDate.value !== this.version)
          this.load(this.latest);
      } else {
        const saved = await createRecord({ apiName: "AI_Agent__c", fields });
        this.clear(saved.id);
      }
      this.dispatchEvent(
        new ShowToastEvent({ title: "Agent saved", variant: "success" })
      );
    } catch (e) {
      this.error =
        e.status === 412
          ? "This agent changed elsewhere. Copy your edits, then reset to load the latest version."
          : message(e);
      return;
    } finally {
      this.saving = false;
    }
    try {
      await refreshApex(this.list);
    } catch {
      this.error = "Agent saved. Reload the page to refresh the list.";
    }
  }
}
