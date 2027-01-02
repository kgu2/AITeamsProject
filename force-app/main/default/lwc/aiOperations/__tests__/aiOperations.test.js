import { createElement } from "lwc";
import Component from "c/aiOperations";
import { nav } from "lightning/navigation";
import overview from "@salesforce/apex/AIOperationsController.overview";
import build from "@salesforce/apex/AIOperationsController.build";
import { chart, clean, compact, duration, percent, scale } from "../format";
jest.mock("lightning/navigation", () => {
  const navigate = jest.fn();
  const NavigationMixin = (Base) =>
    class extends Base {
      navigate(page) {
        navigate(page);
      }
    };
  NavigationMixin.Navigate = "navigate";
  return { NavigationMixin, nav: navigate };
});
jest.mock(
  "@salesforce/apex/AIOperationsController.overview",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIOperationsController.build",
  () => ({ default: jest.fn() }),
  { virtual: true }
);

const agent = (id, name, key, tokens, more = {}) => ({
  id,
  name,
  key,
  model: "model-a",
  steps: 2,
  failed: 0,
  tokens,
  seconds: 30,
  reusedPercent: 50,
  request: 110363,
  requests: 4,
  calls: 7,
  ...more
});
const answer = (more = {}) => ({
  warnPercent: 80,
  budgets: [
    { id: "p1", name: "Demo", used: 200000, allowed: 1000000, buildsLeft: 4 }
  ],
  limits: [
    { key: "Files", label: "Files saved", used: 6, allowed: 2500 },
    { key: "Jobs", label: "Background jobs", used: 32, allowed: 250000 }
  ],
  health: { working: 0, approvals: 0, stalled: 0, recovery: true },
  builds: {
    total: 2,
    finished: 2,
    completed: 1,
    tokens: 300,
    average: 200,
    seconds: 262,
    sample: 20
  },
  runs: {
    more: false,
    rows: [
      {
        id: "r1",
        run: "RUN-000072",
        name: "Green card",
        status: "Completed",
        started: "2027-01-02T04:05:33.000Z",
        tokens: 200,
        allowed: 500,
        seconds: 262,
        waited: 177,
        agentSteps: 5,
        failed: 0
      }
    ]
  },
  agents: [
    agent("a1", "Developer", "developer", 200),
    agent("a2", "Helper", "helper", 100, { request: undefined })
  ],
  days: [
    { day: "2026-12-31", agents: {} },
    { day: "2027-01-01", agents: { a1: 200, a2: 100 } }
  ],
  problems: [
    {
      code: "TOKEN_BUDGET",
      steps: 1,
      builds: 1,
      latest: "2027-01-01T10:00:00.000Z"
    }
  ],
  stepLimits: { request: 120000, requests: 8, calls: 15, sample: 100 },
  ...more
});
// Lets every waiting promise finish, also with fake timers.
const flush = () => new Promise(jest.requireActual("timers").setImmediate);
async function open(data = answer()) {
  overview.mockResolvedValue(data);
  const el = createElement("c-ai-operations", { is: Component });
  document.body.appendChild(el);
  await flush();
  return el;
}
const text = (el) => el.shadowRoot.textContent.replace(/\s+/g, " ");

describe("c-ai-operations", () => {
  beforeEach(() => jest.useFakeTimers());
  afterEach(() => {
    while (document.body.firstChild)
      document.body.removeChild(document.body.firstChild);
    jest.clearAllMocks();
    jest.useRealTimers();
  });

  it("shows usage and limits", async () => {
    const el = await open();
    const all = text(el);
    expect(overview).toHaveBeenCalledWith({ days: 30, largestFirst: false });
    expect(all).toContain("Nothing needs your attention");
    expect(all).toContain("200,000 of 1,000,000 tokens");
    expect(all).toContain("Enough for about 4 more builds");
    expect(all).toContain("6 of 2,500");
    expect(all).toContain("1 of 2 finished builds completed");
    expect(all).toContain("4.4 min");
    expect(all).toContain("67%");
    expect(all).toContain("33%");
    expect(all).toContain("TOKEN_BUDGET");
    // 91% of the request limit is marked with words.
    expect(all).toContain("110,363 of 120,000 · ▲ Nearly full");
  });

  it("lists what needs a person and opens the right tab", async () => {
    const el = await open(
      answer({
        budgets: [
          { id: "p1", name: "Demo", used: 850, allowed: 1000, buildsLeft: 0 },
          { id: "p2", name: "Spent", used: 1000, allowed: 1000, buildsLeft: 0 },
          { id: "p3", name: "Open", used: null, allowed: null }
        ],
        limits: [{ key: "F", label: "Files saved", used: 2400, allowed: 2500 }],
        health: { working: 1, approvals: 2, stalled: 1, recovery: false }
      })
    );
    const items = [...el.shadowRoot.querySelectorAll(".attention li")].map(
      (li) => li.textContent
    );
    expect(items).toHaveLength(6);
    expect(items[0]).toContain("Demo has used 85%");
    expect(items[1]).toContain("New work stops");
    expect(items[2]).toContain("96%: Files saved");
    expect(items[3]).toContain("recovery job is not scheduled");
    expect(items[4]).toContain("1 build without progress");
    expect(items[5]).toContain("2 builds waiting");
    expect(text(el)).toContain("No monthly limit");
    const links = el.shadowRoot.querySelectorAll(".attention button");
    links[0].click();
    expect(nav.mock.calls[0][0].attributes.objectApiName).toBe("AI_Project__c");
    links[links.length - 1].click();
    expect(nav.mock.calls[1][0].attributes.apiName).toBe("My_Approvals");
  });

  it("shows the metrics of each build and of its steps", async () => {
    build.mockResolvedValue({
      more: false,
      steps: [
        {
          id: "s1",
          type: "agent",
          agent: "Developer",
          key: "developer",
          attempt: 2,
          status: "Failed",
          code: "TOKEN_BUDGET",
          seconds: 40,
          input: 37132,
          output: 5716,
          tokens: 42848,
          reusedPercent: 36,
          requests: 5,
          calls: 9
        },
        { id: "s2", type: "approval", status: "Completed", seconds: 75 }
      ]
    });
    const el = await open();
    const root = el.shadowRoot;
    expect(text(el)).toContain("200 of 500");
    expect(text(el)).toContain("3.0 min");
    root.querySelector(".build").click();
    await flush();
    expect(build).toHaveBeenCalledWith({ runId: "r1" });
    expect(root.querySelector(".build").getAttribute("aria-expanded")).toBe(
      "true"
    );
    const detail = root.querySelector(".detail").textContent;
    for (const part of [
      "Failed · TOKEN_BUDGET · attempt 2",
      "42,848",
      "37,132",
      "5,716",
      "36%",
      "Approval",
      "1.3 min"
    ])
      expect(detail).toContain(part);
    root.querySelector(".monitor").click();
    expect(nav).toHaveBeenCalledWith({
      type: "standard__navItemPage",
      attributes: { apiName: "Run_Monitoring" },
      state: { c__runId: "r1" }
    });
    // An open build is refreshed with the page.
    jest.advanceTimersByTime(60000);
    await flush();
    expect(build).toHaveBeenCalledTimes(2);
    root.querySelector(".build").click();
    await flush();
    expect(root.querySelector(".detail")).toBeNull();
  });

  it("orders the builds and reports a build that cannot be read", async () => {
    build.mockRejectedValue({ body: { message: "No access." } });
    const el = await open();
    el.shadowRoot.querySelector(".build").click();
    await flush();
    expect(el.shadowRoot.querySelector(".detail").textContent).toContain(
      "No access."
    );
    el.shadowRoot
      .querySelector(".order")
      .dispatchEvent(
        new CustomEvent("change", { detail: { value: "largest" } })
      );
    await flush();
    expect(overview).toHaveBeenLastCalledWith({
      days: 30,
      largestFirst: true
    });
  });

  it("reads a day with the mouse, the keyboard and as a table", async () => {
    const el = await open();
    const root = el.shadowRoot;
    expect(root.querySelector(".tip")).toBeNull();
    root
      .querySelectorAll(".slot")[1]
      .dispatchEvent(new CustomEvent("mouseenter"));
    await flush();
    expect(root.querySelector(".tip").textContent).toContain("300 tokens");
    expect(root.querySelector(".tip").textContent).toContain("Other agents");
    const plot = root.querySelector(".plot");
    plot.dispatchEvent(new CustomEvent("blur"));
    await flush();
    expect(root.querySelector(".tip")).toBeNull();
    for (const key of ["ArrowLeft", "ArrowLeft"])
      plot.dispatchEvent(new KeyboardEvent("keydown", { key }));
    await flush();
    expect(root.querySelector(".tip").textContent).toContain("0 tokens");
    root.querySelector(".toggle").click();
    await flush();
    const rows = root.querySelectorAll(".days tbody tr");
    expect(rows).toHaveLength(1);
    expect(rows[0].textContent).toContain("300");
  });

  it("lists the agents in the order of the workflow", async () => {
    const el = await open(
      answer({
        agents: [
          agent("a2", "Helper", "helper", 100),
          agent("a3", "Code Reviewer", "code_reviewer", 1),
          agent("a1", "Developer", "developer", 200)
        ]
      })
    );
    expect(
      [...el.shadowRoot.querySelectorAll(".legend li")].map(
        (li) => li.textContent
      )
    ).toEqual(["Developer", "Code Reviewer", "Other agents"]);
  });

  it("works without any data", async () => {
    const el = await open(
      answer({
        budgets: [],
        agents: [],
        problems: [],
        builds: {
          total: 0,
          finished: 0,
          completed: 0,
          tokens: 0,
          average: null,
          seconds: null
        },
        runs: { more: false, rows: [] },
        days: [{ day: "2027-01-01", agents: {} }]
      })
    );
    expect(text(el)).toContain("No agent has worked in this period");
    expect(text(el)).toContain("No builds in this period");
    expect(text(el)).toContain("No step failed");
  });

  it("refreshes, changes the period and keeps old numbers on an error", async () => {
    const el = await open();
    jest.advanceTimersByTime(60000);
    await flush();
    expect(overview).toHaveBeenCalledTimes(2);
    overview.mockRejectedValue({ body: { message: "No access." } });
    el.shadowRoot
      .querySelector("lightning-combobox")
      .dispatchEvent(new CustomEvent("change", { detail: { value: "7" } }));
    await flush();
    expect(overview).toHaveBeenLastCalledWith({
      days: 7,
      largestFirst: false
    });
    expect(text(el)).toContain("No access. The numbers below are from the");
    expect(text(el)).toContain("200,000 of 1,000,000");
    document.body.removeChild(el);
    jest.advanceTimersByTime(600000);
    expect(overview).toHaveBeenCalledTimes(3);
  });
});

describe("format", () => {
  it("writes numbers", () => {
    expect(percent(5, 0)).toBe(0);
    // 99.9% is not "used up".
    expect(percent(999, 1000)).toBe(99);
    expect(compact(2500)).toBe("2,500");
    expect(compact(50000)).toBe("50K");
    expect(compact(1250000)).toBe("1.25M");
    expect(duration(null)).toBe("–");
    expect(duration(45)).toBe("45 s");
    expect(clean("CI_TIMEOUT")).toBe("CI_TIMEOUT");
    expect(clean("<b>")).toBe("Other");
  });
  it("chooses a round scale", () => {
    expect(scale(0)).toBe(1);
    expect(scale(180665)).toBe(50000);
    expect(scale(400)).toBe(100);
    expect(scale(401)).toBe(200);
  });
  it("labels at most seven days, always the last", () => {
    const days = Array.from({ length: 90 }, (_, i) => ({
      day: new Date(Date.UTC(2026, 9, 1 + i)).toISOString().slice(0, 10),
      agents: {}
    }));
    const { columns } = chart(days, [], null);
    expect(columns.filter((c) => c.tick).length).toBeLessThanOrEqual(7);
    expect(columns[89].tick).toBeTruthy();
  });
});
