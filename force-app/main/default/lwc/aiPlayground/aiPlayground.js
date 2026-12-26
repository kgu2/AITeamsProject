import { LightningElement } from "lwc";
import executePrompt from "@salesforce/apex/AIPlaygroundController.executePrompt";

const DEFAULT_MODEL = "gpt-6-luna";
const SAMPLING_MODEL = "gpt-4.1-mini";
const DEFAULTS = {
  model: DEFAULT_MODEL,
  maxOutputTokens: 2000,
  temperature: "",
  systemPrompt: "",
  userPrompt: ""
};

export default class AiPlayground extends LightningElement {
  models = [
    { label: DEFAULT_MODEL + " (default)", value: DEFAULT_MODEL },
    { label: SAMPLING_MODEL, value: SAMPLING_MODEL }
  ];
  form = DEFAULTS;
  running = false;
  result;
  error;
  copyNotice = "";

  get canSample() {
    return this.form.model === SAMPLING_MODEL;
  }

  get copyDisabled() {
    return this.running || !this.result?.outputText;
  }

  get status() {
    if (this.running) return "Running";
    if (this.error) return "Failed";
    return this.result ? this.result.status || "Unavailable" : "Ready";
  }

  get metrics() {
    const r = this.result;
    return [
      { label: "Input tokens", value: r?.inputTokens },
      { label: "Output tokens", value: r?.outputTokens },
      { label: "Total tokens", value: r?.totalTokens },
      {
        label: "Duration",
        value: r?.durationMs != null ? r.durationMs + " ms" : null
      }
    ].map((item) => ({ ...item, value: item.value ?? "Unavailable" }));
  }

  get modelUsed() {
    return this.result?.model || "Unavailable";
  }

  change(event) {
    const { name, value } = event.target;
    this.form = { ...this.form, [name]: value };
    if (name === "model") this.form.temperature = "";
    if (name === "userPrompt") event.target.setCustomValidity("");
  }

  clearOutput() {
    this.result = null;
    this.error = null;
    this.copyNotice = "";
  }

  reset() {
    if (this.running) return;
    this.form = { ...DEFAULTS };
    this.clearOutput();
    const prompt = this.template.querySelector("[data-prompt]");
    prompt.setCustomValidity("");
    prompt.focus();
  }

  async run() {
    if (this.running) return;
    const { userPrompt, systemPrompt, model, maxOutputTokens, temperature } =
      this.form;
    const prompt = this.template.querySelector("[data-prompt]");
    prompt.setCustomValidity(userPrompt.trim() ? "" : "Enter a prompt.");
    const valid = Array.from(
      this.template.querySelectorAll(
        "lightning-input:not([read-only]), lightning-textarea"
      )
    )
      .map((field) => {
        field.reportValidity();
        return field.checkValidity();
      })
      .every(Boolean);
    if (!valid || !userPrompt.trim()) return;

    this.clearOutput();
    this.running = true;
    try {
      this.result = await executePrompt({
        userPrompt,
        systemPrompt: systemPrompt.trim() ? systemPrompt : null,
        model,
        maxOutputTokens: Number(maxOutputTokens),
        temperature:
          this.canSample && temperature !== "" ? Number(temperature) : null,
        topP: null
      });
    } catch (err) {
      this.error =
        (!err?.body?.stackTrace && err?.body?.message) ||
        "Unable to run the prompt. Try again or contact your administrator.";
    } finally {
      this.running = false;
    }
  }

  async copy() {
    if (this.copyDisabled) return;
    const response = this.result;
    try {
      await navigator.clipboard.writeText(response.outputText);
      if (this.result === response) this.copyNotice = "Response copied.";
    } catch {
      if (this.result === response)
        this.copyNotice =
          "Clipboard unavailable. Select the response and copy it manually.";
    }
  }
}
