import { LightningElement, api } from "lwc";
import Confirm from "lightning/confirm";
import Prompt from "lightning/prompt";
const paths = [
  "requirement.priority",
  "requirement.description",
  "requirement.acceptanceCriteria",
  "requirement.additionalContext",
  "sequence",
  "usage.totalTokens",
  "usage.inputTokens",
  "usage.outputTokens"
];
export default class AiWorkflowNodeEditor extends LightningElement {
  @api node;
  @api nodes;
  @api agents;
  @api locked;
  @api types;
  @api transitionNames;
  get options() {
    return this.types.map((value) => ({
      value,
      label: value,
      selected: value === this.node.type
    }));
  }
  get targets() {
    return this.nodes.filter(
      (n) => n.id !== this.node.id && n.type !== "start"
    );
  }
  get transitions() {
    return this.transitionNames.map((key) => {
      const value = this.node.transitions?.[key];
      return {
        key,
        value,
        missing: value && !this.targets.some((n) => n.id === value),
        choices: this.targets.map((n) => ({
          id: n.id,
          label: n.label || n.id,
          selected: n.id === value
        }))
      };
    });
  }
  get isAgent() {
    return this.node.type === "agent";
  }
  get isEnd() {
    return this.node.type === "end";
  }
  get isStart() {
    return this.node.type === "start";
  }
  get isDecision() {
    return this.node.type === "decision";
  }
  get failed() {
    return this.node.outcome === "Failed";
  }
  get completed() {
    return this.node.outcome === "Completed";
  }
  get available() {
    return this.agents.map((a) => ({
      ...a,
      selected: a.Agent_Key__c === this.node.agentKey
    }));
  }
  get missingAgent() {
    return this.node.agentKey && !this.available.some((a) => a.selected);
  }
  get cfg() {
    return this.node.config || {};
  }
  async editConfig() {
    let value = JSON.stringify(this.cfg);
    let message =
      "Enter a JSON object. Only settings supported by this handler affect execution.";
    while (value !== null) {
      // Each prompt needs the preceding answer and must wait for its dialog to close.
      // eslint-disable-next-line no-await-in-loop
      value = await Prompt.open({
        label: "Node configuration",
        message,
        defaultValue: value
      });
      if (value == null) return;
      try {
        const config = JSON.parse(value);
        if (config && typeof config === "object" && !Array.isArray(config)) {
          this.emit({ ...this.node, config });
          return;
        }
      } catch {
        // Preserve invalid input in the next prompt so it can be corrected.
      }
      message =
        "Invalid configuration. Enter a JSON object or cancel to keep the previous settings.";
    }
  }
  get numeric() {
    return (
      this.cfg.path === "sequence" || String(this.cfg.path).startsWith("usage.")
    );
  }
  get inputType() {
    return this.numeric ? "number" : "text";
  }
  get compare() {
    return this.cfg.operator !== "exists";
  }
  get pathOptions() {
    return paths
      .concat(
        this.nodes
          .filter((n) => n.id !== this.node.id && /^[A-Za-z0-9_-]+$/.test(n.id))
          .map((n) => "outputs." + n.id + ".outcome")
      )
      .map((value) => ({ value, selected: value === this.cfg.path }));
  }
  get operators() {
    return [
      "equals",
      "notEquals",
      "exists",
      ...(this.numeric ? ["greaterThan", "lessThan"] : [])
    ].map((value) => ({ value, selected: value === this.cfg.operator }));
  }
  emit(node) {
    this.dispatchEvent(new CustomEvent("editnode", { detail: node }));
  }
  change(e) {
    const { name, value } = e.target;
    if (name === "id") e.target.value = this.node.id;
    this.emit({ ...this.node, [name]: value });
  }
  async changeType(e) {
    const type = e.target.value;
    e.target.value = this.node.type;
    if (!type || type === this.node.type) return;
    if (
      await Confirm.open({
        label: "Change node type",
        message:
          "Reset this node’s configuration, agent, outcome and outgoing transitions for the new type? Incoming links are preserved."
      })
    ) {
      const updated = { ...this.node, type, transitions: {} };
      delete updated.agentKey;
      delete updated.config;
      delete updated.outcome;
      if (type === "end") updated.outcome = "Completed";
      if (type === "decision")
        updated.config = {
          path: "requirement.priority",
          operator: "equals",
          value: "High"
        };
      this.emit(updated);
    }
  }
  renderedCallback() {
    for (const select of this.template.querySelectorAll("select")) {
      const name = select.name;
      const value = this.transitionNames.includes(name)
        ? this.node.transitions?.[name]
        : ["path", "operator"].includes(name)
          ? this.cfg[name]
          : this.node[name];
      select.value = value || "";
    }
  }
  changeEdge(e) {
    this.emit({
      ...this.node,
      transitions: { ...this.node.transitions, [e.target.name]: e.target.value }
    });
  }
  config(e) {
    const { name, value } = e.target;
    const config = { ...this.cfg };
    if (name === "maxTokens" && !value) delete config.maxTokens;
    else
      config[name] =
        e.target.type === "number"
          ? value === ""
            ? null
            : Number(value)
          : value;
    if (name === "operator" && value === "exists") delete config.value;
    if (name === "path") {
      const numeric = value === "sequence" || value.startsWith("usage.");
      if (numeric !== this.numeric) {
        if (["greaterThan", "lessThan"].includes(config.operator))
          config.operator = "equals";
        delete config.value;
      }
    }
    this.emit({ ...this.node, config });
  }
}
