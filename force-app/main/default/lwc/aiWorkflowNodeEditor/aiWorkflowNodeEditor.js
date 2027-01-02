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
  @api startNode;
  activeFilter = {
    criteria: [{ fieldPath: "IsActive", operator: "eq", value: true }]
  };
  get isCI() {
    return this.node.type === "runAutomatedTests";
  }
  get dispatchCI() {
    return this.cfg.mode === "DISPATCH_WORKFLOW";
  }
  get pulls() {
    return this.nodes.filter(
      (n) =>
        n.type === "createPullRequest" &&
        n.config?.sourceNodeId === this.cfg.sourceNodeId &&
        this.upstream(n)
    );
  }
  get correcting() {
    return this.cfg.failurePolicy === "START_REMEDIATION";
  }
  get analysts() {
    return this.nodes.filter(
      (n) =>
        n.type === "agent" && !this.producesChangeSet(n) && this.upstream(n)
    );
  }
  ciOption(e) {
    const { name, value, checked, type } = e.target;
    const config = { ...this.cfg },
      transitions = { ...this.node.transitions };
    if (name === "changeSetSourceNodeId" || name === "qaSourceNodeId")
      config[name] = value;
    else if (type === "checkbox") config[name] = checked;
    else if (!value) delete config[name];
    else if (["minutes", "revisionLimit", "repairs"].includes(name))
      config[name] = Number(value);
    else config[name] = value;
    if (
      !config.autoDebug ||
      !config.validation ||
      config.validation.includes("?")
    ) {
      delete config.autoDebug;
      delete config.revisionLimit;
    }
    if (name === "failurePolicy") {
      if (value === "START_REMEDIATION") {
        config.maxCorrections = 3;
        delete config.analyzeFailure;
      } else {
        delete config.maxCorrections;
        delete config.analysisNodeId;
        delete config.failedStep;
      }
    }
    if (name === "maxCorrections") config.maxCorrections = Number(value);
    if (!config.analyzeFailure) delete transitions.failure;
    if (config.mode !== "DISPATCH_WORKFLOW") delete config.correlation;
    this.emit({ ...this.node, config, transitions });
  }
  get isPull() {
    return this.node.type === "createPullRequest";
  }
  get gitAction() {
    return (
      (this.isCI && !this.cfg.inspect) ||
      this.isPull ||
      this.node.type === "publishChanges"
    );
  }
  get validationOperations() {
    return this.cfg.validation || "";
  }
  get canDebug() {
    return (
      this.applying &&
      !!this.cfg.validation &&
      !this.cfg.validation.includes("?")
    );
  }
  get debugLimit() {
    return this.cfg.revisionLimit ?? 3;
  }
  get qualityGate() {
    return this.cfg.inspect && this.cfg.qaSourceNodeId !== undefined;
  }
  get applying() {
    return this.cfg.inspect && this.cfg.changeSetSourceNodeId !== undefined;
  }
  changeWorkspace(e) {
    const mode = e.target.value;
    const config =
      mode === "ci"
        ? { mode: "MONITOR_EXISTING_RUN" }
        : { inspect: true, mode: "DISPATCH_WORKFLOW", correlation: true };
    if (mode === "apply") config.changeSetSourceNodeId = "";
    if (mode === "qa") {
      config.qaSourceNodeId = "";
      config.validation = "syntax";
    }
    const transitions = { ...this.node.transitions };
    delete transitions.failure;
    this.emit({ ...this.node, config, transitions });
  }
  get sourceLabel() {
    return this.isCI || this.isPull
      ? "Publication source step"
      : "Change-set approval step";
  }
  upstream(n) {
    if (this.reachable(this.node.id, n.id)) return false;
    if (!this.reachable(this.startNode, this.node.id)) return true;
    return (
      this.reachable(this.startNode, n.id) &&
      this.reachable(
        n.transitions?.success || n.transitions?.approved,
        this.node.id
      )
    );
  }
  producesChangeSet(n) {
    const agent = this.agents?.find((a) => a.Agent_Key__c === n.agentKey);
    return agent?.Output_Format__c === "GitHub Change Set";
  }
  get sources() {
    return this.nodes
      .filter((n) => {
        if (!this.upstream(n)) return false;
        return this.isCI || this.isPull
          ? n.type === "publishChanges"
          : n.type === "approval" && n.config?.changeSetSourceNodeId;
      })
      .map((n) => ({ id: n.id, label: (n.label || n.id) + " (" + n.id + ")" }));
  }
  get draftPull() {
    return this.cfg.draft !== false;
  }
  get contexts() {
    return this.nodes
      .filter(
        (n) =>
          n.type === "agent" && this.upstream(n) && !this.producesChangeSet(n)
      )
      .map((n) => ({
        id: n.id,
        checked: this.cfg.contextNodeIds?.includes(n.id) || false
      }));
  }
  togglePull(e) {
    const config = { ...this.cfg };
    if (e.target.name === "draft") config.draft = e.target.checked;
    else {
      const ids = new Set(config.contextNodeIds || []);
      if (e.target.checked) ids.add(e.target.value);
      else ids.delete(e.target.value);
      config.contextNodeIds = [...ids];
    }
    this.emit({ ...this.node, config });
  }
  get isApproval() {
    return this.node.type === "approval";
  }
  get specificUser() {
    return this.cfg.assignment === "specificUser";
  }
  get routed() {
    return this.isApproval && !!this.cfg.feedbackTargets;
  }
  get routeSummary() {
    return Object.entries(this.cfg.feedbackTargets || {})
      .map(([kind, target]) => kind + " → " + target)
      .join(", ");
  }
  get plainApproval() {
    return this.isApproval && !this.routed;
  }
  get revisions() {
    return this.cfg.allowRevision === true;
  }
  get limit() {
    return this.cfg.maxRevisions === undefined ? 3 : this.cfg.maxRevisions;
  }
  reachable(from, to) {
    const pending = [from],
      seen = new Set();
    while (pending.length) {
      const id = pending.pop();
      if (!id || seen.has(id)) continue;
      if (id === to) return true;
      seen.add(id);
      pending.push(
        ...Object.values(this.nodes.find((n) => n.id === id)?.transitions || {})
      );
    }
    return false;
  }
  get changeSetSources() {
    return this.nodes.filter(
      (n) =>
        n.type === "agent" &&
        (this.producesChangeSet(n) ||
          !this.agents?.some(
            (a) =>
              a.Agent_Key__c === n.agentKey && a.Output_Format__c !== undefined
          )) &&
        this.reachable(this.startNode, n.id) &&
        this.reachable(n.transitions?.success, this.node.id)
    );
  }
  get invalidSource() {
    return (
      this.cfg.changeSetSourceNodeId &&
      !this.changeSetSources.some(
        (n) => n.id === this.cfg.changeSetSourceNodeId
      )
    );
  }
  get eligible() {
    const targets = [];
    const seen = new Set([this.node.id]);
    let cursor = this.node.id;
    while (cursor) {
      const destination = cursor;
      const incoming = this.nodes.filter((n) =>
        Object.values(n.transitions || {}).includes(destination)
      );
      if (incoming.length !== 1) break;
      const agent = incoming[0];
      if (
        agent.type !== "agent" ||
        seen.has(agent.id) ||
        agent.transitions.success !== cursor ||
        !this.nodes.some(
          (f) =>
            f.id === agent.transitions.failure &&
            f.type === "end" &&
            f.outcome === "Failed"
        ) ||
        !this.reachable(this.startNode, agent.id) ||
        this.reachable(this.node.id, agent.id)
      )
        break;
      targets.unshift(agent);
      seen.add(agent.id);
      cursor = agent.id;
    }
    return targets;
  }
  get invalidTarget() {
    return (
      this.cfg.revisionTargetNodeId &&
      !this.eligible.some((n) => n.id === this.cfg.revisionTargetNodeId)
    );
  }
  get problems() {
    const errors = [];
    if (!this.node.label?.trim() || this.node.label.length > 255)
      errors.push("Enter a display name of 1–255 characters.");
    if (!["specificUser", "runInitiator"].includes(this.cfg.assignment))
      errors.push("Choose an approver assignment.");
    if (
      this.specificUser &&
      !/^005[a-zA-Z0-9]{12}([a-zA-Z0-9]{3})?$/.test(this.cfg.userId)
    )
      errors.push("Choose an active Salesforce user.");
    if (
      typeof this.cfg.instructions !== "string" ||
      !this.cfg.instructions.trim() ||
      this.cfg.instructions.length > 8192
    )
      errors.push("Enter review instructions of 1–8192 characters.");
    const next = this.node.transitions?.approved;
    if (
      !this.targets.some((n) => n.id === next) ||
      this.reachable(next, this.node.id) ||
      Object.keys(this.node.transitions || {}).length !== 1
    )
      errors.push(
        "Choose a valid approved continuation without a loop. Only approved routing is supported."
      );
    if (this.invalidSource)
      errors.push("Choose an upstream change-set source.");
    if (this.revisions) {
      if (!this.cfg.revisionTargetNodeId || this.invalidTarget)
        errors.push(
          "Select an eligible revision target. Check incoming and failure routes."
        );
      if (!Number.isInteger(this.limit) || this.limit < 1 || this.limit > 10)
        errors.push("Maximum revisions must be a whole number from 1 to 10.");
    }
    return errors;
  }
  chooseReviewer(event) {
    const config = { ...this.cfg, userId: event.detail.recordId };
    if (!config.userId) delete config.userId;
    this.emit({ ...this.node, config });
  }
  toggleRevision(event) {
    const config = { ...this.cfg, allowRevision: event.target.checked };
    delete config.revisionTargetNodeId;
    if (config.allowRevision) config.maxRevisions = 3;
    else delete config.maxRevisions;
    this.emit({ ...this.node, config });
  }
  @api agents;
  @api locked;
  @api types;
  @api transitionNames;
  get options() {
    return this.types.map((value) => ({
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
                : value,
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
      if (type === "runAutomatedTests")
        updated.config = { mode: "MONITOR_EXISTING_RUN" };
      if (type === "createPullRequest") updated.config = { draft: true };
      if (type === "approval")
        updated.config = { assignment: "runInitiator", instructions: "" };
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
      if (name === "workspaceAction") {
        select.value = this.qualityGate
          ? "qa"
          : this.applying
            ? "apply"
            : this.cfg.inspect
              ? "inspect"
              : "ci";
        continue;
      }
      const value = this.transitionNames.includes(name)
        ? this.node.transitions?.[name]
        : [
              "path",
              "operator",
              "assignment",
              "mode",
              "pullNodeId",
              "analysisNodeId",
              "failurePolicy",
              "sourceNodeId",
              "revisionTargetNodeId",
              "qaSourceNodeId",
              "changeSetSourceNodeId"
            ].includes(name)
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
    if (this.isCI && name === "sourceNodeId") delete config.pullNodeId;
    if (name === "maxTokens" && !value) delete config.maxTokens;
    else
      config[name] =
        e.target.type === "number"
          ? value === ""
            ? null
            : Number(value)
          : value;
    if (name === "changeSetSourceNodeId" && !value)
      delete config.changeSetSourceNodeId;
    if (name === "assignment" && value !== "specificUser") delete config.userId;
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
