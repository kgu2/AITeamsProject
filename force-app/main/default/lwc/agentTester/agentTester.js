import { LightningElement, api } from "lwc";
import previewPrompt from "@salesforce/apex/AgentTestingController.previewPrompt";
import executeAgent from "@salesforce/apex/AgentTestingController.executeAgent";

export default class AgentTester extends LightningElement {
  current;
  answers = {};
  preview;
  result;
  pending = "";
  error = "";
  notice = "";
  revision = 0;
  inputGeneration = 0;

  @api get context() {
    return this.current;
  }
  set context(value) {
    if (
      value?.id !== this.current?.id ||
      value?.version !== this.current?.version
    ) {
      this.reset();
    }
    this.current = value;
  }
  get agent() {
    return this.current?.agent || {};
  }
  get summary() {
    const a = this.agent;
    return [
      ["Agent", a.Name],
      ["Agent Key", a.Agent_Key__c],
      ["Status", a.Is_Active__c ? "Active" : "Inactive"],
      ["Provider", a.Provider__c],
      ["Model", a.Model__c || "Inherited default"],
      ["Max output tokens", a.Max_Output_Tokens__c ?? "Inherited default"],
      ["Output", a.Output_Format__c || "Text"]
    ].map(([label, value]) => ({ label, value: value ?? "Unavailable" }));
  }
  get direct() {
    return !this.agent.User_Prompt_Template__c?.trim();
  }
  get inputs() {
    const keys = this.direct ? ["userPrompt"] : this.current.variables;
    return keys.map((name) => ({
      key: this.inputGeneration + ":" + name,
      name,
      label: this.direct ? "User prompt" : name,
      value: Object.hasOwn(this.answers, name) ? this.answers[name] : ""
    }));
  }
  get busy() {
    return Boolean(this.pending);
  }
  get disabled() {
    return !!this.pending || !this.current?.id || !this.agent.Is_Active__c;
  }
  get metrics() {
    const r = this.result;
    return [
      ["Status", r.status],
      ["Model", r.model],
      ["Input tokens", r.inputTokens],
      ["Output tokens", r.outputTokens],
      ["Total tokens", r.totalTokens],
      ["Duration", r.durationMs == null ? null : r.durationMs + " ms"]
    ].map(([label, value]) => ({ label, value: value ?? "Unavailable" }));
  }
  clear() {
    this.revision++;
    this.preview = undefined;
    this.result = undefined;
    this.error = "";
    this.notice = "";
  }
  reset() {
    this.inputGeneration++;
    this.answers = {};
    this.clear();
  }
  change(event) {
    this.clear();
    this.answers = { ...this.answers, [event.target.name]: event.target.value };
  }
  async request(event) {
    if (this.disabled) return;
    const previewing = event.currentTarget.dataset.action === "preview";
    this.clear();
    const missing = this.inputs.find((i) => !i.value.trim());
    if (missing) {
      this.error = "Enter a value for " + missing.label + ".";
      return;
    }
    const params = {
      agentId: this.current.id,
      userPrompt: this.direct ? this.answers.userPrompt : null,
      variables: this.direct ? {} : { ...this.answers }
    };
    const revision = this.revision;
    this.pending = previewing ? "Preparing preview" : "Executing agent";
    this.dispatchEvent(new CustomEvent("activity", { detail: true }));
    try {
      const data = await (previewing
        ? previewPrompt(params)
        : executeAgent(params));
      if (revision !== this.revision) return;
      if (previewing) this.preview = data;
      else this.result = data;
    } catch (e) {
      if (revision === this.revision)
        this.error =
          (!e?.body?.stackTrace && e?.body?.message) ||
          "Unable to test the agent. Check your configuration and access.";
    } finally {
      this.pending = "";
      this.dispatchEvent(new CustomEvent("activity", { detail: false }));
    }
  }
  async copy() {
    const result = this.result;
    try {
      await navigator.clipboard.writeText(result.outputText);
      if (this.result === result) this.notice = "Response copied.";
    } catch {
      if (this.result === result)
        this.notice =
          "Clipboard unavailable. Select the response and copy it manually.";
    }
  }
}
