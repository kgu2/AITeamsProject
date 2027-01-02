import { LightningElement } from "lwc";
import { NavigationMixin } from "lightning/navigation";
import overview from "@salesforce/apex/AIOperationsController.overview";
import buildSteps from "@salesforce/apex/AIOperationsController.build";
import { chart, clean, duration, percent, number, shortDay } from "./format";

const REFRESH = 60000;
const RANGES = [7, 30, 90].map((days) => ({
  label: `Last ${days} days`,
  value: String(days)
}));
// A color belongs to an agent, never to its place in a list. The order is that
// of the workflow, and it keeps similar colors apart in the chart.
const COLORS = {
  business_analyst: "#257de0",
  solution_architect: "#f47230",
  developer: "#00b894",
  qa_engineer: "#f2a600",
  code_reviewer: "#ee7fac"
};
const OTHER = { id: "other", name: "Other agents", color: "#8e8e8e" };
const ORDERS = [
  { label: "Newest first", value: "newest" },
  { label: "Most tokens first", value: "largest" }
];
const KINDS = {
  approval: "Approval",
  decision: "Decision",
  publishChanges: "Publish",
  createPullRequest: "Pull request",
  runAutomatedTests: "Tests on GitHub"
};
const ORDER = Object.keys(COLORS);
const placeOf = (agent) => ORDER.indexOf(agent.key) + 1 || 99;
const colorOf = (agent) => COLORS[agent.key] || OTHER.color;
const swatch = (color) => `background:${color}`;
const plural = (n, word) => `${number(n)} ${word}${n === 1 ? "" : "s"}`;

export default class AiOperations extends NavigationMixin(LightningElement) {
  ranges = RANGES;
  range = "30";
  orders = ORDERS;
  order = "newest";
  openId;
  steps;
  stepsError;
  data;
  error;
  busy = false;
  updated;
  asTable = false;
  selected = null;
  timer;
  version = 0;

  connectedCallback() {
    this.load();
  }
  disconnectedCallback() {
    this.version++;
    clearTimeout(this.timer);
  }

  async load() {
    const version = ++this.version;
    clearTimeout(this.timer);
    this.busy = true;
    try {
      const data = await overview({
        days: Number(this.range),
        largestFirst: this.order === "largest"
      });
      if (version !== this.version) return;
      this.data = {
        ...data,
        agents: [...data.agents].sort((a, b) => placeOf(a) - placeOf(b))
      };
      if (data.runs.rows.some((r) => r.id === this.openId)) this.loadSteps();
      else this.openId = null;
      this.error = null;
      this.updated = new Date().toLocaleTimeString([], {
        hour: "numeric",
        minute: "2-digit"
      });
    } catch (e) {
      if (version !== this.version) return;
      // Older numbers stay on the screen, and the message says so.
      this.error =
        (e?.body?.message || "Unable to load usage and limits.") +
        (this.data ? " The numbers below are from the last update." : "");
    }
    this.busy = false;
    this.schedule();
  }
  schedule() {
    clearTimeout(this.timer);
    // eslint-disable-next-line @lwc/lwc/no-async-operation
    this.timer = setTimeout(
      () => (document.hidden ? this.schedule() : this.load()),
      REFRESH
    );
  }
  changeRange(event) {
    this.range = event.detail.value;
    this.selected = null;
    this.load();
  }

  changeOrder(event) {
    this.order = event.detail.value;
    this.load();
  }
  toggleBuild(event) {
    const { id } = event.currentTarget.dataset;
    this.steps = null;
    this.stepsError = null;
    this.openId = id === this.openId ? null : id;
    if (this.openId) this.loadSteps();
  }
  async loadSteps() {
    const id = this.openId;
    try {
      const steps = await buildSteps({ runId: id });
      if (id !== this.openId) return;
      this.steps = steps;
      this.stepsError = null;
    } catch (e) {
      if (id === this.openId)
        this.stepsError = e?.body?.message || "Unable to load this build.";
    }
  }

  get loading() {
    return this.busy && !this.data;
  }
  get contentCss() {
    return this.busy ? "content busy" : "content";
  }
  get period() {
    return `Last ${this.range} days`;
  }

  // A meter says with a word, not only with a color, that it is nearly full.
  meter(used, allowed) {
    const share = percent(used, allowed);
    const state =
      share >= 100 ? "full" : share >= this.data.warnPercent ? "high" : "";
    return {
      text: `${number(used)} of ${number(allowed)}`,
      share: `${share}%`,
      note: { full: "✕ Used up", high: "▲ Nearly full" }[state],
      css: `meter ${state}`.trim(),
      fill: `width:${Math.min(100, share)}%`
    };
  }
  get budgets() {
    return this.data.budgets.map((b) => ({
      id: b.id,
      label: b.name,
      limited: b.allowed != null,
      detail:
        b.buildsLeft == null
          ? null
          : b.buildsLeft === 0
            ? "Not enough left for a build of average size."
            : `Enough for about ${plural(b.buildsLeft, "more build")} of average size.`,
      ...(b.allowed == null ? {} : this.meter(b.used, b.allowed))
    }));
  }
  get limits() {
    return this.data.limits.map((l) => ({
      key: l.key,
      label: l.label,
      ...this.meter(l.used, l.allowed)
    }));
  }

  get attention() {
    const { budgets, limits, health, warnPercent } = this.data;
    const items = [];
    const add = (key, text, tab, action) =>
      items.push({ key, text, tab, action });
    for (const b of budgets) {
      if (b.allowed == null) continue;
      const share = percent(b.used, b.allowed);
      if (share >= 100)
        add(
          b.id,
          `${b.name} has used its token budget for this month. New work stops until you raise it.`,
          "AI_Project__c",
          "Open projects"
        );
      else if (share >= warnPercent)
        add(
          b.id,
          `${b.name} has used ${share}% of its token budget for this month.`,
          "AI_Project__c",
          "Open projects"
        );
    }
    for (const l of limits) {
      const share = percent(l.used, l.allowed);
      if (share >= warnPercent)
        add(l.key, `Salesforce limit at ${share}%: ${l.label}.`);
    }
    if (!health.recovery)
      add(
        "recovery",
        "The hourly recovery job is not scheduled. Lost work will not restart by itself."
      );
    if (health.stalled)
      add(
        "stalled",
        `${plural(health.stalled, "build")} without progress for more than an hour.`,
        "Run_Monitoring",
        "Open Run Monitoring"
      );
    if (health.approvals)
      add(
        "approvals",
        `${plural(health.approvals, "build")} waiting for an approval.`,
        "My_Approvals",
        "Open My Approvals"
      );
    return items;
  }
  get calm() {
    return !this.attention.length;
  }
  get workingNow() {
    const n = this.data.health.working;
    return n ? `${plural(n, "build")} working now` : "No build is working now";
  }

  get tiles() {
    const b = this.data.builds;
    return [
      { label: "Tokens used", value: number(b.tokens) },
      {
        label: "Builds",
        value: number(b.total),
        note: b.finished
          ? `${b.completed} of ${b.finished} finished builds completed`
          : "None finished yet"
      },
      {
        label: "Tokens per completed build",
        value: b.average == null ? "–" : number(b.average)
      },
      {
        label: "Work time per build",
        value: duration(b.seconds),
        note: "Without the wait for approvals"
      }
    ];
  }

  get hasUsage() {
    return this.data.agents.some((a) => a.tokens > 0);
  }
  // Agents that share the gray color are one series in the chart.
  get series() {
    const used = this.data.agents.filter((a) => a.tokens > 0);
    const named = used
      .filter((a) => COLORS[a.key])
      .map((a) => ({ id: a.id, name: a.name, color: colorOf(a) }));
    return (named.length < used.length ? [...named, OTHER] : named).map(
      (s) => ({ ...s, swatch: swatch(s.color) })
    );
  }
  get chart() {
    return chart(this.data.days, this.series, this.selected);
  }
  get plotLabel() {
    return `Tokens per day, ${this.period.toLowerCase()}. Use the arrow keys to read each day, or show the table.`;
  }
  get viewLabel() {
    return this.asTable ? "Show as chart" : "Show as table";
  }
  toggleView() {
    this.asTable = !this.asTable;
    this.selected = null;
  }
  point(event) {
    this.selected = Number(event.currentTarget.dataset.index);
  }
  leave() {
    this.selected = null;
  }
  walk(event) {
    const last = this.data.days.length - 1;
    const now = this.selected ?? last + 1;
    const next = {
      ArrowLeft: Math.max(0, now - 1),
      ArrowRight: Math.min(last, this.selected == null ? 0 : now + 1),
      Home: 0,
      End: last
    }[event.key];
    if (next === undefined) return;
    event.preventDefault();
    this.selected = next;
  }

  get agents() {
    const total = this.data.agents.reduce((sum, a) => sum + a.tokens, 0);
    const most = Math.max(1, ...this.data.agents.map((a) => a.tokens));
    return this.data.agents.map((a) => ({
      id: a.id,
      name: a.name,
      model: a.model,
      swatch: swatch(colorOf(a)),
      steps: number(a.steps),
      failed: number(a.failed),
      tokens: number(a.tokens),
      share: total ? `${Math.round((100 * a.tokens) / total)}%` : "–",
      bar: `width:${(100 * a.tokens) / most}%;${swatch(colorOf(a))}`,
      perStep: a.steps ? number(a.tokens / a.steps) : "–",
      time: duration(a.seconds),
      reused: a.reusedPercent == null ? "–" : `${a.reusedPercent}%`
    }));
  }
  get stepLimits() {
    const max = this.data.stepLimits;
    return this.data.agents
      .filter((a) => a.request != null)
      .map((a) => ({
        id: a.id,
        name: a.name,
        swatch: swatch(colorOf(a)),
        cells: [
          { key: "request", ...this.meter(a.request, max.request) },
          { key: "requests", ...this.meter(a.requests, max.requests) },
          { key: "calls", ...this.meter(a.calls, max.calls) }
        ]
      }));
  }
  get hasStepLimits() {
    return this.stepLimits.length > 0;
  }

  get builds() {
    return this.data.runs.rows.map((r) => {
      const open = r.id === this.openId;
      return {
        id: r.id,
        detailKey: `${r.id}-steps`,
        name: r.name,
        about: `${r.run} · ${shortDay(r.started)}`,
        status: r.status,
        limited: r.allowed > 0,
        tokens: number(r.tokens),
        ...(r.allowed > 0 ? this.meter(r.tokens, r.allowed) : {}),
        work: duration(r.seconds),
        waited: duration(r.waited),
        agentSteps: number(r.agentSteps),
        failed: number(r.failed),
        open,
        expanded: String(open),
        arrow: open ? "▾" : "▸"
      };
    });
  }
  get hasBuilds() {
    return this.data.runs.rows.length > 0;
  }
  get moreBuilds() {
    return this.data.runs.more;
  }
  get buildSteps() {
    return (this.steps?.steps || []).map((s) => {
      const agent = s.type === "agent";
      return {
        id: s.id,
        name: agent ? s.agent || "Deleted agent" : KINDS[s.type] || s.type,
        swatch: agent ? swatch(colorOf(s)) : "visibility:hidden",
        about: [
          s.status,
          s.code && clean(s.code),
          s.attempt > 1 && `attempt ${s.attempt}`
        ]
          .filter(Boolean)
          .join(" · "),
        time: duration(s.seconds),
        input: agent ? number(s.input) : "–",
        output: agent ? number(s.output) : "–",
        tokens: agent ? number(s.tokens) : "–",
        reused: s.reusedPercent == null ? "–" : `${s.reusedPercent}%`,
        requests: s.requests ?? "–",
        calls: s.calls ?? "–"
      };
    });
  }
  get moreSteps() {
    return this.steps?.more;
  }

  get problems() {
    return this.data.problems.map((p) => ({
      ...p,
      code: clean(p.code),
      latest: shortDay(p.latest)
    }));
  }
  get hasProblems() {
    return this.data.problems.length > 0;
  }

  openTab(event) {
    this.go(event.currentTarget.dataset.tab);
  }
  openRun(event) {
    this.go("Run_Monitoring", { c__runId: event.currentTarget.dataset.id });
  }
  go(apiName, state = {}) {
    this[NavigationMixin.Navigate](
      apiName.endsWith("__c")
        ? {
            type: "standard__objectPage",
            attributes: { objectApiName: apiName, actionName: "home" }
          }
        : { type: "standard__navItemPage", attributes: { apiName }, state }
    );
  }
}
