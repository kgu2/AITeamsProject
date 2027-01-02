import { createElement } from "lwc";
import Component from "c/aiOffice";
import builds from "@salesforce/apex/AIOfficeController.builds";
import watch from "@salesforce/apex/AIOfficeController.watch";
jest.mock(
  "@salesforce/apex/AIOfficeController.builds",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AIOfficeController.watch",
  () => ({ default: jest.fn() }),
  { virtual: true }
);

const NOW = Date.UTC(2027, 0, 2, 4, 10);
const ago = (seconds) => new Date(NOW - seconds * 1000).toISOString();
const team = [
  { key: "business_analyst", name: "Business Analyst" },
  { key: "developer", name: "Developer" }
];
const step = (id, type, key, more = {}) => ({
  id,
  type,
  key,
  status: "Completed",
  outcome: type === "approval" ? "Approved" : "success",
  started: ago(100),
  completed: ago(90),
  tokens: 1200,
  events: [],
  ...more
});
const done = {
  id: "old",
  run: "RUN-1",
  name: "Green card",
  status: "Completed",
  started: ago(120),
  completed: ago(55),
  team,
  steps: [
    step("1", "agent", "business_analyst", {
      events: ["Round 1 · read_file · path=a/b.js · OK"]
    }),
    step("2", "approval"),
    step("3", "createPullRequest")
  ]
};
const busy = {
  ...done,
  id: "new",
  run: "RUN-2",
  status: "In Progress",
  completed: null,
  steps: [
    step("1", "agent", "business_analyst"),
    step("2", "agent", "developer", {
      status: "Queued",
      started: ago(20),
      completed: null
    })
  ]
};
const serve = (...all) => {
  builds.mockResolvedValue(all);
  watch.mockImplementation(async ({ runId }) => ({
    ...all.find((b) => b.id === runId),
    now: new Date(Date.now()).toISOString()
  }));
};
const pass = (ms) => jest.advanceTimersByTimeAsync(ms);
async function open() {
  const element = createElement("c-ai-office", { is: Component });
  document.body.appendChild(element);
  await pass(0);
  return element;
}
const one = (element, css) => element.shadowRoot.querySelector(css);
const all = (element, css) => [...element.shadowRoot.querySelectorAll(css)];
const desk = (element, key) =>
  all(element, "c-ai-office-desk").find((d) => d.agentKey === key);

beforeEach(() => jest.useFakeTimers({ now: NOW }));
afterEach(() => {
  // LWC only notices removeChild here.
  while (document.body.firstChild)
    document.body.removeChild(document.body.firstChild);
  jest.useRealTimers();
  jest.resetAllMocks();
});

it("plays a finished build until its end, and again", async () => {
  serve(done);
  const element = await open();
  expect(one(element, ".badge").textContent).toBe("Replay");
  expect(one(element, ".play").label).toBe("Pause");
  await pass(1500);
  expect(one(element, ".bubble strong").textContent).toBe("Reading b.js");
  expect(desk(element, "business_analyst").pose).toBe("read");
  expect(desk(element, "developer").pose).toBe("idle");
  await pass(30000);
  expect(one(element, ".ending").textContent).toContain(
    "The pull request is ready."
  );
  expect(one(element, ".screen strong").textContent).toBe("1:05");
  expect(desk(element, "business_analyst").mark).toBe("done");
  expect(desk(element, "business_analyst").detail).toBe(
    "1 file read · 1,200 tokens"
  );
  expect(all(element, ".unit.ready")).toHaveLength(1);
  one(element, ".play").click();
  await pass(200);
  expect(one(element, ".ending")).toBeNull();
});
it("pauses, and goes to a chosen step", async () => {
  serve(done);
  const element = await open();
  one(element, ".play").click();
  await pass(5000);
  expect(one(element, ".bubble")).toBeNull();
  expect(one(element, ".room").className).toContain("still");
  all(element, ".part")[1].click();
  await pass(1500);
  expect(one(element, ".bubble").textContent).toContain(
    "Waiting for a decision"
  );
  expect(one(element, ".part.on").textContent).toBe("Approval");
});
it("changes the speed", async () => {
  serve(done);
  const element = await open();
  one(element, ".speed").dispatchEvent(
    new CustomEvent("change", { detail: { value: "4" } })
  );
  await pass(4500);
  expect(one(element, ".ending")).not.toBeNull();
  expect(one(element, ".room").className).not.toContain("still");
});
it("shows why a build stopped", async () => {
  serve({
    ...done,
    status: "Failed",
    steps: [
      step("1", "agent", "developer", {
        status: "Failed",
        code: "TOKEN_BUDGET"
      })
    ]
  });
  const element = await open();
  await pass(20000);
  expect(one(element, ".ending").textContent).toBe(
    "StoppedDeveloper: TOKEN_BUDGET"
  );
  expect(desk(element, "developer").mark).toBe("failed");
  expect(all(element, ".confetti")).toHaveLength(0);
});
it("opens a running build first and follows it", async () => {
  serve(done, busy);
  const element = await open();
  expect(one(element, ".badge").textContent).toBe("Live");
  expect(one(element, ".play")).toBeNull();
  expect(one(element, ".bubble").textContent).toContain("for 0:20");
  expect(one(element, ".part.on").textContent).toBe("Developer");
  await pass(2000);
  expect(one(element, ".bubble").textContent).toContain("for 0:22");
  serve(done, { ...busy, status: "Completed", completed: ago(0) });
  await pass(3000);
  expect(one(element, ".badge").textContent).toBe("Replay");
  expect(one(element, ".ending")).not.toBeNull();
});
it("offers a build that starts during a replay, then asks often", async () => {
  serve(done);
  const element = await open();
  expect(one(element, ".notice")).toBeNull();
  serve(busy, done);
  await pass(15000);
  one(element, ".golive").click();
  await pass(0);
  expect(one(element, ".badge").textContent).toBe("Live");
  watch.mockClear();
  await pass(4100);
  expect(watch).toHaveBeenCalledTimes(1);
});
it("stops asking when the tab is left during a request", async () => {
  serve(busy);
  const element = await open();
  let answer;
  watch.mockImplementation(
    () =>
      new Promise((resolve) => {
        answer = resolve;
      })
  );
  await pass(4100);
  document.body.removeChild(element);
  answer({ ...busy, now: ago(0) });
  watch.mockClear();
  await pass(60000);
  expect(watch).not.toHaveBeenCalled();
  expect(jest.getTimerCount()).toBe(0);
});
it("explains an empty office and an error", async () => {
  serve();
  expect(one(await open(), ".card h2").textContent).toBe(
    "The office is still quiet"
  );
  builds.mockRejectedValue({ body: { message: "No access." } });
  const element = await open();
  expect(one(element, ".problem").textContent).toBe("No access.");
  expect(one(element, ".loading")).toBeNull();
});
