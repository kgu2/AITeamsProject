// Turns the saved steps of a build into scenes that can be played. Every action
// comes from the log of the step. Only the speed differs: short actions get
// enough time to be read, and long waits are shortened.
export const MOVE = 1.2; // Seconds that the folder needs to the next desk.
const CALM = "idle";
const WRITING = {
  business_analyst: "Writing the requirements",
  solution_architect: "Writing the design",
  developer: "Writing the code",
  qa_engineer: "Writing the test report",
  code_reviewer: "Writing the review"
};
const MACHINE = {
  publishChanges: {
    busy: "Creating the branch",
    done: "The branch is ready",
    failed: "The branch could not be created"
  },
  createPullRequest: {
    busy: "Opening the pull request",
    done: "The pull request is open",
    failed: "The pull request could not be opened"
  },
  runAutomatedTests: {
    busy: "Running the tests",
    done: "The tests passed",
    failed: "The tests did not pass"
  }
};
// Results of the tests that run before the approval. They never stop a build.
const EARLY = {
  "Tests passed": ["done", "The tests passed"],
  "Tests failed": ["stuck", "The tests found a problem"],
  "Tests not run": ["stuck", "The tests could not run"]
};
const READ = ["read_file", "github_read_file"];
const LIST = [
  "list_files",
  "github_list_directory",
  "github_get_repository_tree"
];
const LOOK = [
  "github_get_repository",
  "github_get_branch",
  "github_list_branches"
];
const within = (low, value, high) => Math.min(high, Math.max(low, value));
const beat = (pose, text, seconds, more) => ({ pose, text, seconds, ...more });
const writing = (key) => WRITING[key] || "Writing the result";
const time = (value) => (value ? new Date(value).getTime() : null);

function fileOf(detail) {
  const path = /path=(.+)$/.exec(detail || "")?.[1];
  return path && !path.startsWith("[") ? path.split("/").pop() : null;
}
function toolBeat([, tool, detail, status]) {
  if (status === "CACHED") return null;
  const ok = status === "OK";
  if (READ.includes(tool)) {
    const file = fileOf(detail) || "a file";
    return ok
      ? beat("read", `Reading ${file}`, 0.8, { file: true })
      : beat("stuck", `Could not read ${file}`, 1);
  }
  if (LIST.includes(tool))
    return beat("search", "Looking through the files", 1);
  if (tool === "search_code") return beat("search", "Searching the code", 1);
  if (LOOK.includes(tool))
    return beat("search", "Checking the repository", 0.6);
  if (tool === "request_validation")
    return beat("think", "Asking for a check", 1);
  return null;
}
// One line of the log of an agent. Lines that only count something are left out.
export function parse(line, key) {
  const model = /^Round \d+ model · (\d+) ms · \d+ tokens · (\d+) calls/.exec(
    line
  );
  if (model)
    return Number(model[2]) > 0
      ? beat(
          "think",
          "Thinking about what to read",
          within(0.8, model[1] / 3000, 2.5)
        )
      : beat("write", writing(key), within(2, model[1] / 3000, 6));
  if (/^Round \d+ HTTP_429/.test(line))
    return beat("stuck", "Waiting, the model is busy", 1.5);
  if (/^Round \d+ (HTTP_5\d\d|CONNECT_FAILED)/.test(line))
    return beat("stuck", "Waiting, the model is not available", 1.5);
  const shared = /^Shared files ([1-9]\d*)/.exec(line);
  if (shared)
    return beat(
      "read",
      `Going through ${shared[1]} files from the folder`,
      within(1, shared[1] * 0.3, 3),
      { file: true }
    );
  if (/^Round \d+ · /.test(line)) return toolBeat(line.split(" · "));
  if (line.startsWith("Repository pinned"))
    return beat("search", "Opening the repository", 0.8);
  if (line.startsWith("AGENTS.md SUCCESS"))
    return beat("read", "Reading the project rules", 0.8);
  if (line.startsWith("Second attempt"))
    return beat("stuck", "Something was missing. Trying again", 1.8);
  if (line === "Validated change set")
    return beat("done", "The code passed the safety check", 1.2);
  return null;
}

function agentBeats(step) {
  const beats = (step.events || [])
    .map((line) => parse(line, step.key))
    .filter(Boolean)
    // The same action twice in a row is one scene.
    .filter((b, i, all) => !i || b.text !== all[i - 1].text);
  return beats.length ? beats : [beat("write", writing(step.key), 3)];
}
function ending(step) {
  if (step.status === "Cancelled") return beat("stuck", "Cancelled", 1.5);
  if (step.status === "Failed")
    return beat("failed", `Stopped: ${step.code || "no reason saved"}`, 2.5, {
      code: step.code
    });
  return null;
}
function beatsOf(step) {
  const stop = ending(step);
  if (step.type === "approval") {
    const said = {
      "Changes Requested": beat("stuck", "Asked for changes", 1.8),
      Rejected: beat("failed", "Rejected", 2.5)
    }[step.outcome];
    return [
      beat("wait", "Waiting for a decision", 1.8),
      stop || said || beat("stamp", "Approved", 1.4)
    ];
  }
  const machine = MACHINE[step.type];
  if (EARLY[step.outcome])
    return [beat("busy", machine.busy, 2.2), beat(...EARLY[step.outcome], 1.6)];
  if (machine)
    return [
      beat("busy", machine.busy, 2.2),
      step.status === "Completed"
        ? beat("done", machine.done, 1.2)
        : {
            ...(stop || beat("failed", machine.failed, 2)),
            text: machine.failed,
            code: null
          }
    ];
  return stop ? [...agentBeats(step), stop] : agentBeats(step);
}
export const placeFor = (step) => {
  if (step.type === "agent") return step.key || "deleted";
  return step.type === "approval" ? "approval" : "github";
};
const running = (step) =>
  !["Completed", "Failed", "Cancelled"].includes(step.status);

export function story(data) {
  const begin = time(data.started);
  let played = 0;
  const scenes = data.steps
    .filter((s) => !running(s))
    .map((step) => {
      const beats = beatsOf(step);
      const from = played;
      let at = from + MOVE;
      const timed = beats.map((b) => {
        const start = at;
        at += b.seconds;
        return { ...b, at: start };
      });
      played = at;
      const real = (time(step.started) - begin) / 1000;
      return {
        id: step.id,
        place: placeFor(step),
        type: step.type,
        status: step.status,
        tokens: step.tokens,
        files: beats.filter((b) => b.file).length,
        beats: timed,
        from,
        to: played,
        realFrom: real,
        realTo: step.completed ? (time(step.completed) - begin) / 1000 : real
      };
    });
  return { scenes, length: played };
}

// What has to be on the screen at a moment of the replay.
export function frame(tale, at) {
  const { scenes, length } = tale;
  if (!scenes.length) return { index: -1, pose: CALM, real: 0, over: true };
  const t = within(0, at, length);
  let index = scenes.findIndex((s) => t < s.to);
  if (index < 0) index = scenes.length - 1;
  const scene = scenes[index];
  const over = t >= length;
  const moving = t < scene.from + MOVE;
  const now = moving
    ? null
    : scene.beats.reduce((last, b) => (b.at <= t ? b : last), scene.beats[0]);
  const share = within(
    0,
    (t - scene.from - MOVE) / (scene.to - scene.from - MOVE),
    1
  );
  return {
    index,
    over,
    place: scene.place,
    pose: now ? now.pose : CALM,
    text: now ? now.text : null,
    beat: now ? scene.beats.indexOf(now) : -1,
    real: scene.realFrom + share * (scene.realTo - scene.realFrom)
  };
}

// What has to be on the screen now, for a build that is still working.
export function live(data, now) {
  const current = [...data.steps].reverse().find(running);
  const last = data.steps[data.steps.length - 1];
  const real = Math.max(0, (now - time(data.started)) / 1000);
  if (!current)
    return {
      place: last ? placeFor(last) : null,
      pose: CALM,
      text: last ? "Handing over" : "Starting",
      real,
      since: null
    };
  const since = Math.max(0, (now - time(current.started)) / 1000);
  const place = placeFor(current);
  if (current.type === "approval")
    return {
      id: current.id,
      place,
      pose: "wait",
      text: "Waiting for a decision",
      real,
      since
    };
  if (MACHINE[current.type])
    return {
      id: current.id,
      place,
      pose: "busy",
      text: MACHINE[current.type].busy,
      real,
      since
    };
  // The log of a running step can be older than what it does at this moment.
  const saved = agentSaved(current);
  return {
    id: current.id,
    place,
    pose: "write",
    text: "Working on it",
    saved: saved && saved.text,
    real,
    since
  };
}
function agentSaved(step) {
  return (step.events || [])
    .map((line) => parse(line, step.key))
    .filter(Boolean)
    .pop();
}

// Two rows of desks. The approval desk is in the middle of the front row.
export function floor(team, width, height) {
  const columns = Math.max(3, Math.ceil((team.length + 1) / 2));
  const middle = Math.floor(columns / 2);
  const slots = [];
  for (let c = 0; c < columns; c++) slots.push({ c, row: 0 });
  for (let c = 0; c < columns; c++) if (c !== middle) slots.push({ c, row: 1 });
  const column = width / columns;
  const scale = Math.min(1, column / 300);
  const place = (key, name, { c, row }) => ({
    key,
    name,
    scale,
    x: column * (c + 0.5),
    y: height * (row ? 0.96 : 0.49)
  });
  return [
    ...team.map((a, i) => place(a.key, a.name, slots[i])),
    place("approval", "Approval", { c: middle, row: 1 })
  ];
}
export function clock(seconds) {
  const s = Math.max(0, Math.floor(seconds || 0));
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;
}
