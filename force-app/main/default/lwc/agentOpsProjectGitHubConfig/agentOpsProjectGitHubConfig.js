import ciWorkflows from "@salesforce/apex/AIProjectGitHubController.ciWorkflows";
import configureCI from "@salesforce/apex/AIProjectGitHubController.configureCI";
import { LightningElement, api, wire } from "lwc";
import load from "@salesforce/apex/AIProjectGitHubController.load";
import save from "@salesforce/apex/AIProjectGitHubController.save";
import verify from "@salesforce/apex/AIProjectGitHubController.verify";
import branches from "@salesforce/apex/AIProjectGitHubController.branches";
import { getRecord, notifyRecordUpdateAvailable } from "lightning/uiRecordApi";

const watched = {
  owner: "GitHub_Owner__c",
  repo: "GitHub_Repository__c",
  enabled: "GitHub_Enabled__c",
  target: "GitHub_Target_Branch__c",
  status: "GitHub_Connection_Status__c"
};
const purposes = [
  { label: "Pull request checks", value: "pullRequest" },
  { label: "Isolated workspace checks", value: "inspection" }
];
const fields = Object.values(watched).map((name) => "AI_Project__c." + name);

export default class AgentOpsProjectGitHubConfig extends LightningElement {
  idValue;
  version = 0;
  saved;
  draft = {};
  busy = false;
  dirty = false;
  options = [];
  error;
  notice;
  @wire(getRecord, { recordId: "$recordId", fields })
  onRecord({ data }) {
    if (!data || this.busy || !this.saved || data.id !== this.recordId) return;
    if (
      Object.entries(watched).some(
        ([key, name]) =>
          (data.fields[name]?.value ?? "") !== (this.saved[key] ?? "")
      )
    ) {
      this.saved = undefined;
      if (this.dirty) {
        this.error =
          "Project changed. Reload saved settings to review the latest version.";
      } else {
        this.reload();
      }
    }
  }
  @api get recordId() {
    return this.idValue;
  }
  set recordId(value) {
    if (value === this.idValue) return;
    this.ciOptions = [];
    this.idValue = value;
    this.version++;
    this.busy = false;
    this.saved = undefined;
    this.draft = {};
    this.options = [];
    this.dirty = false;
    if (value) this.reload();
  }
  ci = {};
  ciOptions = [];
  policies = {};
  purpose = "pullRequest";
  purposes = purposes;
  get savedPolicies() {
    return purposes.map(({ label, value }) => {
      const policy = this.policies[value];
      return {
        value,
        label,
        text: policy ? policy.name : "Not set"
      };
    });
  }
  get workflowOptions() {
    return this.ciOptions.filter((x) => x.purpose === this.purpose);
  }
  changePurpose(e) {
    this.purpose = e.detail.value;
    this.showPolicy();
  }
  showPolicy() {
    const inspection = this.purpose === "inspection";
    const policy = this.policies[this.purpose];
    this.ci = policy || {
      mode: inspection ? "DISPATCH_WORKFLOW" : "MONITOR_EXISTING_RUN",
      minutes: 30,
      intervalMinutes: 1,
      correlation: inspection
    };
    if (
      policy &&
      !this.ciOptions.some((x) => x.value === String(policy.workflowId))
    )
      this.ciOptions = [
        ...this.ciOptions,
        {
          label: policy.name + " (" + policy.path + ")",
          value: String(policy.workflowId),
          purpose: this.purpose
        }
      ];
  }
  get manageCI() {
    return (
      this.saved?.canManageCI &&
      this.saved.status === "Connected" &&
      !this.dirty
    );
  }
  get dispatching() {
    return this.ci.mode === "DISPATCH_WORKFLOW";
  }
  get ciModes() {
    return [
      { label: "Disabled", value: "DISABLED" },
      { label: "Monitor existing CI", value: "MONITOR_EXISTING_RUN" },
      { label: "Dispatch approved workflow", value: "DISPATCH_WORKFLOW" }
    ].filter(
      (x) => this.purpose !== "inspection" || x.value !== "MONITOR_EXISTING_RUN"
    );
  }
  changeCI(e) {
    const { name, checked } = e.target;
    const ci = { ...this.ci };
    if (name === "correlation") ci.correlation = checked;
    else if (name === "mode") ci.mode = e.detail.value;
    else ci[name] = Number(e.detail?.value ?? e.target.value);
    if (ci.mode !== "DISPATCH_WORKFLOW") ci.correlation = false;
    this.ci = ci;
  }
  get selectedWorkflow() {
    return String(this.ci.workflowId || "");
  }
  listCI() {
    return this.run(ciWorkflows);
  }
  saveCI() {
    return this.run(configureCI);
  }
  get locked() {
    return this.busy || !this.saved?.canEdit;
  }
  get saveDisabled() {
    return this.locked || !this.dirty;
  }
  get testDisabled() {
    return this.locked || this.dirty || !this.saved?.enabled;
  }
  get hasBranches() {
    return this.options.length > 0;
  }
  get status() {
    return this.dirty ? "Unsaved changes" : this.saved?.status;
  }
  get showSaved() {
    return this.saved && !this.dirty;
  }
  change(event) {
    const field = event.target.name;
    const value =
      field === "enabled"
        ? event.target.checked
        : (event.detail?.value ?? event.target.value);
    this.draft = { ...this.draft, [field]: value };
    if (field !== "target") this.options = [];
    this.dirty = true;
    this.error = undefined;
    this.notice = undefined;
  }
  reload() {
    return this.run(load);
  }
  saveConfig() {
    if (
      !Array.from(this.template.querySelectorAll("lightning-input")).every(
        (input) => input.reportValidity()
      )
    )
      return;
    this.run(save);
  }
  test() {
    return this.run(verify);
  }
  refresh() {
    return this.run(branches);
  }
  async run(action) {
    if (this.busy || !this.recordId) return;
    const seq = ++this.version;
    const args = { recordId: this.recordId };
    if (action !== load) args.expected = this.saved.version;
    if (action === configureCI) {
      args.settings = JSON.stringify(this.ci);
      args.inspection = this.purpose === "inspection";
    }
    if (action === save) Object.assign(args, this.draft);
    this.busy = true;
    this.error = undefined;
    this.notice = undefined;
    try {
      const result = await action(args);
      if (seq !== this.version) return;
      if (action === ciWorkflows) {
        this.ciOptions = JSON.parse(result);
        if (!this.ciOptions.length)
          this.notice = "No eligible active test workflows found.";
        return;
      }
      if (action === branches) {
        this.options = (result.names || []).map((value) => ({
          label: value,
          value
        }));
        this.notice = result.more
          ? "Showing up to 300 branches. Enter other branches manually."
          : "Branches refreshed.";
      } else {
        this.saved = result;
        this.policies = result.ciPolicies ? JSON.parse(result.ciPolicies) : {};
        this.ciOptions = [];
        this.showPolicy();
        if (action === configureCI) this.notice = "Testing policy saved.";
        this.draft = {
          enabled: result.enabled,
          owner: result.owner || "",
          repo: result.repo || "",
          target: result.target || ""
        };
        this.options = [];
        this.dirty = false;
        if (action === save || action === verify) {
          this.notice =
            action === save
              ? "Configuration saved."
              : "Repository and branch verified.";
          notifyRecordUpdateAvailable([{ recordId: this.recordId }]).catch(
            () => {}
          );
        }
      }
      if (result.error) {
        this.notice = undefined;
        this.error = result.error;
      }
    } catch (e) {
      if (seq === this.version) {
        this.error =
          e.body?.message || "Request failed. Reload and check project access.";
        if (action !== save && action !== configureCI && action !== ciWorkflows)
          this.saved = undefined;
        this.options = [];
      }
    } finally {
      if (seq === this.version) this.busy = false;
    }
  }
}
