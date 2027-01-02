import { LightningElement, wire } from "lwc";
import Confirm from "lightning/confirm";
import { CurrentPageReference, NavigationMixin } from "lightning/navigation";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import home from "@salesforce/apex/AIBuildController.home";
import start from "@salesforce/apex/AIBuildController.start";
import retry from "@salesforce/apex/AIBuildController.retry";
import resume from "@salesforce/apex/AIBuildController.resume";
import progress from "@salesforce/apex/AIBuildController.progress";
import result from "@salesforce/apex/AIBuildController.result";
import delivery from "@salesforce/apex/AIBuildController.delivery";
import cancel from "@salesforce/apex/AIRunController.cancel";

const TAB = "AgentOps_Build";
const STATES = {
  working: "Working",
  approval: "Needs your approval",
  done: "Finished",
  stopped: "Stopped",
  rejected: "Rejected",
  cancelled: "Cancelled"
};
const MARKS = {
  done: "✓",
  working: "●",
  approval: "!",
  stopped: "✕",
  rejected: "✕",
  cancelled: "–"
};
const SPOKEN = { done: "finished", todo: "not started" };
const DOING = {
  Understand: "Reading your request and the current code.",
  Design: "Working out how to build it.",
  Build: "Writing the code.",
  Check: "Testing the code and checking it against your request.",
  Review: "Reviewing the code.",
  Publish: "Sending the approved code to GitHub.",
  Test: "Waiting for the automatic checks on GitHub."
};
// What happened to the pull request after the build.
const DELIVERY = {
  draft: { label: "Ready to merge", css: "approval" },
  open: { label: "Ready to merge", css: "approval" },
  closed: {
    label: "Not merged",
    title: "The pull request was closed without merging.",
    text: "Nothing was deployed."
  },
  merged: {
    label: "Merged",
    css: "done",
    title: "The change is merged.",
    text: "Automatic deployment is not set up for this project, so this page cannot tell whether it is in Salesforce."
  },
  waiting: {
    label: "Merged",
    css: "working",
    title: "The change is merged. Waiting for the deployment to start.",
    text: "This page updates by itself."
  },
  deploying: {
    label: "Deploying",
    css: "working",
    title: "The change is being deployed to Salesforce.",
    text: "This page updates by itself."
  },
  deployed: {
    label: "Deployed",
    css: "done",
    title: "The change is in Salesforce.",
    text: "Refresh the Salesforce page that you changed to see it."
  },
  nothing: {
    label: "Merged",
    css: "done",
    title: "The change is merged. Nothing was deployed.",
    text: "It holds no files that are deployed automatically."
  },
  none: {
    label: "Not deployed",
    css: "stopped",
    title: "The change is merged, but no deployment started.",
    text: "Ask your administrator to check the deployment workflow on GitHub."
  },
  failed: {
    label: "Deployment failed",
    css: "stopped",
    title: "The change is merged, but its deployment failed.",
    text: "The change is not confirmed in Salesforce."
  }
};
const AFTER = { draft: 30000, open: 30000, waiting: 10000, deploying: 10000 };
const message = (e) =>
  e?.body?.message || "Something went wrong. Refresh the page and try again.";

export default class AiBuild extends NavigationMixin(LightningElement) {
  projects;
  builds = [];
  projectId;
  request = "";
  details = "";
  showDetails = false;
  runId;
  build;
  opened = {};
  delivery;
  busy = false;
  loading = true;
  error;
  timer;
  version = 0;
  away = false;

  connectedCallback() {
    this.away = false;
    this.loadHome();
  }
  disconnectedCallback() {
    this.away = true;
    this.version++;
    clearTimeout(this.timer);
  }
  @wire(CurrentPageReference) route(ref) {
    if (ref?.attributes?.apiName !== TAB) return;
    const id = ref.state?.c__runId || null;
    if (id !== (this.runId || null)) this.show(id);
  }

  async loadHome() {
    try {
      const data = await home();
      this.projects = data.projects;
      this.builds = data.builds.map((b) => ({
        ...b,
        // The date component accepts a number, not an ISO string.
        created: new Date(b.created).getTime(),
        status: STATES[b.state],
        css: "status " + b.state
      }));
      if (!this.projects.some((p) => p.id === this.projectId))
        this.projectId = this.projects[0]?.id;
      this.labelBuilds();
    } catch (e) {
      if (!this.runId) this.error = message(e);
    } finally {
      this.loading = false;
    }
  }

  // Finished builds show whether the change reached Salesforce.
  labelBuilds() {
    this.builds
      .filter((b) => b.state === "done")
      .slice(0, 5)
      .forEach(async ({ runId }) => {
        try {
          const found = DELIVERY[(await delivery({ runId }))?.state];
          if (found)
            this.builds = this.builds.map((b) => {
              return b.runId === runId
                ? {
                    ...b,
                    status: found.label,
                    css: "status " + (found.css || "")
                  }
                : b;
            });
        } catch {
          // The list still shows that the build is finished.
        }
      });
  }

  // New request
  get atHome() {
    return !this.runId;
  }
  get ready() {
    return this.projects?.length > 0;
  }
  get missing() {
    return this.projects && !this.projects.length;
  }
  get several() {
    return this.projects?.length > 1;
  }
  get projectOptions() {
    return this.projects.map((p) => ({ label: p.name, value: p.id }));
  }
  get project() {
    return this.projects?.find((p) => p.id === this.projectId);
  }
  get startDisabled() {
    return this.busy || !this.request.trim() || !!this.project?.problem;
  }
  get hasBuilds() {
    return this.builds.length > 0;
  }
  type(event) {
    this[event.target.name] = event.target.value;
    this.error = null;
  }
  chooseProject(event) {
    this.projectId = event.detail.value;
  }
  addDetails() {
    this.showDetails = true;
  }
  async startBuild() {
    if (this.startDisabled) return;
    await this.act(async () => {
      const id = await start({
        projectId: this.projectId,
        request: this.request,
        details: this.details
      });
      this.request = "";
      this.details = "";
      this.showDetails = false;
      this.go(id);
    });
  }

  // One build
  go(id) {
    this.show(id);
    this[NavigationMixin.Navigate]({
      type: "standard__navItemPage",
      attributes: { apiName: TAB },
      state: id ? { c__runId: id } : {}
    });
  }
  openBuild(event) {
    this.go(event.currentTarget.dataset.id);
  }
  goHome() {
    this.go(null);
  }
  show(id) {
    this.version++;
    clearTimeout(this.timer);
    this.runId = id;
    this.build = null;
    this.delivery = null;
    this.opened = {};
    this.error = null;
    if (id) this.refresh();
    else this.loadHome();
  }
  async refresh() {
    const version = ++this.version;
    clearTimeout(this.timer);
    let delay = 5000;
    try {
      const data = await progress({ runId: this.runId });
      if (version !== this.version) return;
      this.build = data;
      this.error = null;
      if (data.state === "approval") delay = 30000;
      else if (data.state === "done" && this.pullUrl) {
        const found = await this.readDelivery();
        if (version !== this.version) return;
        this.delivery = found;
        delay = found ? AFTER[found.state] : 60000;
      } else if (data.state !== "working") delay = 0;
    } catch (e) {
      if (version !== this.version) return;
      this.error = message(e);
      delay = 30000;
    }
    if (delay && !this.away) this.later(delay);
  }
  later(delay) {
    // eslint-disable-next-line @lwc/lwc/no-async-operation
    this.timer = setTimeout(() => {
      if (document.visibilityState === "hidden") this.later(delay);
      else this.refresh();
    }, delay);
  }
  async readDelivery() {
    try {
      return await delivery({ runId: this.runId });
    } catch {
      // Unknown is not the same as finished, so the build text stays.
      return null;
    }
  }
  get waiting() {
    return !this.build && !this.error;
  }
  get status() {
    return this.outcome?.label || STATES[this.build.state];
  }
  get statusCss() {
    return "status " + (this.outcome ? this.outcome.css : this.build.state);
  }
  get steps() {
    return this.build.steps.map((s) => ({
      ...s,
      mark: MARKS[s.state] || "",
      css: "step " + s.state,
      spoken: SPOKEN[s.state] || STATES[s.state],
      current: ["done", "todo"].includes(s.state) ? null : "step"
    }));
  }
  get working() {
    return this.build.state === "working";
  }
  get doing() {
    return DOING[this.build.phase] || "Working on: " + this.build.phase;
  }
  get approving() {
    return this.build.state === "approval" && this.build.approvalStep;
  }
  get outcome() {
    return this.build.state === "done"
      ? DELIVERY[this.delivery?.state]
      : undefined;
  }
  // The pull request still needs the user.
  get done() {
    return this.build.state === "done" && !this.outcome?.title;
  }
  get delivered() {
    return !!this.outcome?.title;
  }
  get deliveredCss() {
    return "card " + ({ done: "good", stopped: "bad" }[this.outcome.css] || "");
  }
  get problems() {
    const source = this.stopped ? this.build : this.delivery;
    return (source.problems || []).map((text, key) => ({ key, text }));
  }
  get notes() {
    return (this.delivery.notes || []).map((text, key) => ({ key, text }));
  }
  get hasNotes() {
    return this.notes.length > 0;
  }
  get deploymentUrl() {
    const url = this.delivery.url;
    return url?.startsWith("https://github.com/") ? url : null;
  }
  get deploymentFailed() {
    return this.delivery.state === "failed";
  }
  get mergeText() {
    return this.delivery?.deploys
      ? "Merging it also deploys it to Salesforce."
      : "";
  }
  get stopped() {
    return this.build.state === "stopped";
  }
  get ended() {
    return ["rejected", "cancelled"].includes(this.build.state);
  }
  get endedText() {
    return this.build.state === "rejected"
      ? "This build was rejected. Nothing more will happen."
      : "This build was cancelled. Work that already started on GitHub may still finish.";
  }
  get pullUrl() {
    const url = this.build.pull?.url;
    return url?.startsWith("https://github.com/") ? url : null;
  }
  get doneText() {
    if (!this.pullUrl) return "All steps are finished.";
    if (this.build.checks === "passed")
      return "The automatic checks passed and the pull request is ready.";
    return "The pull request is ready. No automatic checks were confirmed in this build.";
  }
  get canRetry() {
    return ["stopped", "cancelled"].includes(this.build.state);
  }
  get canRepeat() {
    return this.canRetry && !this.build.unclear;
  }
  get canContinue() {
    return this.stopped && this.build.canContinue === true;
  }
  get repeatLabel() {
    return this.canContinue ? "Start over" : "Try again";
  }
  get editVariant() {
    return this.build.unclear ? "brand" : "neutral";
  }
  get results() {
    return this.build.results.map((r) => ({
      ...r,
      open: !!this.opened[r.stepId]?.open,
      body: this.opened[r.stepId]?.body,
      failed: this.opened[r.stepId]?.failed
    }));
  }
  get hasResults() {
    return this.build.results.length > 0;
  }
  async toggleResult(event) {
    const id = event.currentTarget.dataset.id;
    const item = this.opened[id] || {};
    const set = (patch) => {
      this.opened = {
        ...this.opened,
        [id]: { ...this.opened[id], ...patch }
      };
    };
    set({ open: !item.open, failed: null });
    if (item.open || item.body !== undefined) return;
    const run = this.runId;
    try {
      const body = await result({ runId: run, stepId: id });
      if (run === this.runId) set({ body: body || "" });
    } catch (e) {
      if (run === this.runId) set({ open: false, failed: message(e) });
    }
  }
  decided(event) {
    const text = event.detail.message;
    if (text)
      this.dispatchEvent(
        new ShowToastEvent({ title: text, variant: "success" })
      );
    this.refresh();
  }
  async stop() {
    const id = this.runId;
    const confirmed = await Confirm.open({
      label: "Cancel this build?",
      message: "The agents stop. You can start again later."
    });
    if (!confirmed || id !== this.runId) return;
    await this.act(async () => {
      await cancel({ runId: id });
      await this.refresh();
    });
  }
  retryBuild() {
    return this.act(async () => this.go(await retry({ runId: this.runId })));
  }
  continueBuild() {
    return this.act(async () => {
      await resume({ runId: this.runId });
      await this.refresh();
    });
  }
  editRequest() {
    const { request, details } = this.build;
    this.go(null);
    this.request = request || "";
    this.details = details || "";
    this.showDetails = !!details;
  }
  startFix() {
    const { name } = this.build;
    const problems = this.problems.map((p) => "- " + p.text).join("\n");
    this.go(null);
    this.request =
      `Fix the deployment of "${name}". The change is merged, but Salesforce refused it.` +
      (problems ? "\n\nReported problems:\n" + problems : "");
    this.details = "The deployment to Salesforce succeeds.";
    this.showDetails = true;
  }
  openDetails() {
    this[NavigationMixin.Navigate]({
      type: "standard__navItemPage",
      attributes: { apiName: "Run_Monitoring" },
      state: { c__runId: this.runId }
    });
  }
  async act(work) {
    if (this.busy) return;
    this.busy = true;
    this.error = null;
    try {
      await work();
    } catch (e) {
      this.error = message(e);
    } finally {
      this.busy = false;
    }
  }
}
