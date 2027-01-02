import { clock, floor, frame, live, MOVE, parse, story } from "../story";

const time = (second) => new Date(Date.UTC(2027, 0, 2, 4, 0, second));
const at = (second) => time(second).toISOString();
const step = (id, type, more = {}) => ({
  id,
  type,
  key: type === "agent" ? "developer" : null,
  status: "Completed",
  outcome: "success",
  started: at(0),
  completed: at(10),
  tokens: 100,
  events: [],
  ...more
});
const texts = (steps) =>
  story({ started: at(0), steps }).scenes.map((s) =>
    s.beats.map((b) => b.text)
  );

describe("one line of the log", () => {
  it.each([
    [
      "Round 1 model · 6000 ms · 900 tokens · 2 calls",
      "think",
      "Thinking about what to read"
    ],
    [
      "Round 2 model · 9000 ms · 900 tokens · 0 calls",
      "write",
      "Writing the code"
    ],
    [
      "Round 1 · read_file · path=force-app/a/helloRecord.js · OK",
      "read",
      "Reading helloRecord.js"
    ],
    [
      "Round 1 · read_file · path=force-app/a/gone.js · NOT_FOUND",
      "stuck",
      "Could not read gone.js"
    ],
    ["Round 1 · read_file · path=[hidden] · OK", "read", "Reading a file"],
    ["Round 1 · search_code · query=x · OK", "search", "Searching the code"],
    ["Round 3 HTTP_429", "stuck", "Waiting, the model is busy"],
    [
      "Round 3 HTTP_503 retry 1",
      "stuck",
      "Waiting, the model is not available"
    ],
    [
      "Shared files 6 · a.js, b.js",
      "read",
      "Going through 6 files from the folder"
    ]
  ])("%s", (line, pose, text) => {
    expect(parse(line, "developer")).toMatchObject({ pose, text });
  });
  it("leaves out lines without an action", () => {
    expect(parse("Something else", "developer")).toBeNull();
    expect(
      parse("Round 1 · read_file · path=a.js · CACHED", "developer")
    ).toBeNull();
    expect(
      parse("Round 1 · unknown_tool · path=a.js · OK", "developer")
    ).toBeNull();
  });
});

describe("the replay", () => {
  it("joins the same action and always shows something", () => {
    const line = "Round 1 · search_code · query=x · OK";
    expect(
      texts([
        step("a", "agent", { events: [line, line] }),
        step("b", "agent", { key: "someone_new" })
      ])
    ).toEqual([["Searching the code"], ["Writing the result"]]);
  });
  it("shows each decision of a person", () => {
    const said = (outcome) => step("a", "approval", { outcome });
    expect(
      texts([
        said("Approved"),
        said("Changes Requested"),
        said("Rejected")
      ]).map((t) => t[1])
    ).toEqual(["Approved", "Asked for changes", "Rejected"]);
  });
  it("shows failures of agents and of GitHub", () => {
    const more = { status: "Failed", code: "TOKEN_BUDGET" };
    const [agent, tests] = texts([
      step("a", "agent", more),
      step("b", "runAutomatedTests", more)
    ]);
    expect(agent.pop()).toBe("Stopped: TOKEN_BUDGET");
    expect(tests).toEqual(["Running the tests", "The tests did not pass"]);
  });
  it("shows the result of the tests before the approval", () => {
    const played = (outcome) =>
      story({
        started: at(0),
        steps: [step("a", "runAutomatedTests", { outcome })]
      }).scenes[0].beats.map((b) => b.text);
    expect(played("Tests passed").pop()).toBe("The tests passed");
    expect(played("Tests failed").pop()).toBe("The tests found a problem");
    expect(played("Tests not run").pop()).toBe("The tests could not run");
  });
  it("moves the folder first, then plays, then ends", () => {
    const tale = story({
      started: at(0),
      steps: [
        step("a", "agent"),
        step("b", "approval", { started: at(10), completed: at(50) }),
        step("c", "agent", { status: "Queued", completed: null })
      ]
    });
    expect(tale.scenes).toHaveLength(2);
    expect(frame(tale, 0)).toMatchObject({
      index: 0,
      place: "developer",
      text: null,
      real: 0
    });
    expect(frame(tale, MOVE).text).toBe("Writing the code");
    const second = tale.scenes[1].from;
    expect(frame(tale, second)).toMatchObject({
      index: 1,
      place: "approval",
      real: 10
    });
    expect(frame(tale, tale.length + 5)).toMatchObject({
      over: true,
      real: 50
    });
  });
  it("survives a build without steps", () => {
    const tale = story({ started: at(0), steps: [] });
    expect(frame(tale, 3)).toMatchObject({ index: -1, over: true });
  });
});

describe("a build that works", () => {
  const now = time(30).getTime();
  const watch = (...steps) => live({ started: at(0), steps }, now);
  it("shows the running agent and its last saved action", () => {
    expect(
      watch(
        step("a", "approval"),
        step("b", "agent", {
          status: "Queued",
          started: at(20),
          completed: null,
          events: ["Round 1 · read_file · path=a/b.js · OK"]
        })
      )
    ).toMatchObject({
      id: "b",
      place: "developer",
      pose: "write",
      saved: "Reading b.js",
      real: 30,
      since: 10
    });
  });
  it("shows approvals and GitHub", () => {
    expect(
      watch(step("a", "approval", { status: "Waiting for Approval" }))
    ).toMatchObject({ place: "approval", pose: "wait" });
    expect(
      watch(step("a", "createPullRequest", { status: "Queued" }))
    ).toMatchObject({ place: "github", pose: "busy" });
  });
  it("shows the time between two steps", () => {
    expect(watch()).toMatchObject({ place: null, text: "Starting" });
    expect(watch(step("a", "agent"))).toMatchObject({
      place: "developer",
      text: "Handing over"
    });
  });
});

it.each([0, 1, 5, 6, 11])("gives %i agents a desk of their own", (count) => {
  const team = Array.from({ length: count }, (_, i) => ({
    key: `a${i}`,
    name: `A${i}`
  }));
  const desks = floor(team, 930, 680);
  expect(desks).toHaveLength(count + 1);
  expect(new Set(desks.map((d) => `${d.x}/${d.y}`)).size).toBe(count + 1);
  desks.forEach((d) => {
    expect(d.x).toBeGreaterThan(0);
    expect(d.x).toBeLessThan(930);
  });
});
it("writes minutes and seconds", () => {
  expect([0, 65, 600, null].map(clock)).toEqual([
    "0:00",
    "1:05",
    "10:00",
    "0:00"
  ]);
});
