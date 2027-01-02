// Runs the fixed requirements in requirements.json and records the results.
//   node scripts/benchmark/benchmark.mjs start B01 B02     start runs
//   node scripts/benchmark/benchmark.mjs watch             approve early gates, save final reviews
//   node scripts/benchmark/benchmark.mjs approve B01 "why" publish one reviewed change
//   node scripts/benchmark/benchmark.mjs report            measure and write results.json
// Every run uses model tokens and opens a draft pull request. See docs/QUALITY.md.
import { execFile } from "node:child_process";
import { mkdirSync, readFileSync, writeFileSync, existsSync } from "node:fs";
import { join } from "node:path";
import { promisify } from "node:util";

const run = promisify(execFile);
const here = import.meta.dirname;
const ORG = process.env.AGENTOPS_ORG || "agentops-dev";
const DIR = process.env.BENCHMARK_DIR || join(here, "work");
const SET = JSON.parse(readFileSync(join(here, "requirements.json"), "utf8"));
const STATE = join(DIR, "runs.json");
const ENDED = ["Completed", "Failed", "Cancelled", "Rejected"];
// The only gates that may be approved without a person.
const EARLY = ["requirements_approval", "design_approval"];
const key = (gate) => gate.Step_Run__r.Node_Key__c;
const API = "/services/data/v67.0";
mkdirSync(DIR, { recursive: true });
const runs = existsSync(STATE) ? JSON.parse(readFileSync(STATE, "utf8")) : {};
const save = () => writeFileSync(STATE, JSON.stringify(runs, null, 2) + "\n");

const sf = async (...args) => {
  const options = { maxBuffer: 64e6, shell: process.platform === "win32" };
  const quoted = options.shell
    ? args.map((a) => (/[\s"&|<>^()%]/.test(a) ? `"${a}"` : a))
    : args;
  try {
    return (await run("sf", quoted, options)).stdout;
  } catch (error) {
    return error.stdout || Promise.reject(error);
  }
};
const query = async (soql) => {
  const file = join(DIR, `q${Math.random().toString(36).slice(2)}.soql`);
  writeFileSync(file, soql);
  const data = JSON.parse(
    await sf("data", "query", "-o", ORG, "--file", file, "--json")
  );
  (await import("node:fs")).rmSync(file);
  if (data.status) throw new Error(data.message);
  return data.result.records;
};
const apex = async (code) => {
  const file = join(DIR, `a${Math.random().toString(36).slice(2)}.apex`);
  writeFileSync(file, code);
  const data = JSON.parse(
    await sf("apex", "run", "-o", ORG, "--file", file, "--json")
  );
  (await import("node:fs")).rmSync(file);
  const result = data.result ?? data.data;
  if (!result?.success)
    throw new Error(
      result?.exceptionMessage || result?.compileProblem || data.message
    );
  return [...result.logs.matchAll(/USER_DEBUG.*?\|DEBUG\|OUT:(.*)/g)].map((m) =>
    m[1].trim()
  );
};
const text = (value) =>
  `'${value
    .replaceAll("\\", "\\\\")
    .replaceAll("'", "\\'")
    .replaceAll("\n", "\\n")}'`;
const list = (ids) => ids.map((id) => `'${id}'`).join(",");
const item = (id) => SET.requirements.find((r) => r.id === id);

async function start(ids) {
  for (const id of ids) {
    const r = item(id);
    const [runId] = await apex(
      `AI_Project__c p = [SELECT Id FROM AI_Project__c WHERE Build_Workflow_Key__c != NULL LIMIT 1];
System.debug('OUT:' + AIBuildController.start(p.Id, ${text(r.request)}, ${text(r.details)}));`
    );
    runs[id] = { runId, started: new Date().toISOString() };
    save();
    console.log(id, runId);
  }
}

// The saved output of a step, from the record or from its File.
async function output(step) {
  const result = JSON.parse(step.Output__c ?? "{}").result ?? {};
  if (!result.versionId) return result.text ?? "";
  return sf(
    "api",
    "request",
    "rest",
    "-o",
    ORG,
    `${API}/sobjects/ContentVersion/${result.versionId}/VersionData`
  );
}
async function saveReview(id, gate) {
  const steps = await query(
    `SELECT Node_Key__c, Output__c FROM AI_Step_Run__c WHERE Run__c = '${runs[id].runId}' AND Node_Type__c = 'agent' AND Status__c = 'Completed' ORDER BY Sequence__c`
  );
  const folder = join(DIR, id);
  mkdirSync(folder, { recursive: true });
  const latest = new Map(steps.map((s) => [s.Node_Key__c, s]));
  await Promise.all(
    [...latest].map(async ([key, s]) =>
      writeFileSync(join(folder, `${key}.txt`), await output(s))
    )
  );
  runs[id].final = gate.Id;
  save();
  console.log(id, "ready for final review in", folder);
}
const gates = () =>
  query(
    `SELECT Id, Run__c, Step_Run__r.Node_Key__c FROM AI_Approval__c WHERE Status__c = 'Pending' AND Run__c IN (${list(Object.values(runs).map((r) => r.runId))})`
  );
const byRun = (runId) =>
  Object.keys(runs).find((id) => runs[id].runId === runId);

// Requirement and design gates only. A person reviews every final approval.
async function watch(minutes) {
  const until = Date.now() + minutes * 60000;
  for (;;) {
    const pending = await gates();
    const early = pending.filter((g) => EARLY.includes(key(g)));
    const final = pending.filter(
      (g) => !EARLY.includes(key(g)) && runs[byRun(g.Run__c)].final !== g.Id
    );
    if (early.length)
      await apex(
        `for (Id key : new List<Id>{${list(early.map((g) => g.Id))}}) AIApprovalService.approve(key, 'Benchmark run. Approved automatically.');`
      ).catch((error) => console.log("approval:", error.message));
    for (const g of final) await saveReview(byRun(g.Run__c), g);
    const states = await query(
      `SELECT Id, Status__c, Current_Node_Key__c, Total_Tokens__c FROM AI_Run__c WHERE Id IN (${list(Object.values(runs).map((r) => r.runId))})`
    );
    for (const s of states) {
      const r = runs[byRun(s.Id)];
      const now = `${s.Status__c} ${s.Current_Node_Key__c ?? ""}`.trim();
      if (r.now !== now) console.log(byRun(s.Id), now, s.Total_Tokens__c);
      r.now = now;
    }
    save();
    const waiting = new Set(
      pending.filter((g) => !EARLY.includes(key(g))).map((g) => g.Run__c)
    );
    if (states.every((s) => ENDED.includes(s.Status__c) || waiting.has(s.Id)))
      return;
    if (Date.now() > until) return console.log("still running");
    await new Promise((done) => setTimeout(done, 12000));
  }
}

// Uses the same service as the review page, with the identity that was shown.
async function decide(id, action, comment) {
  const call = {
    approve: "AIApprovalService.approve(key, note, identity)",
    reject: "AIApprovalService.reject(key, note)",
    changes: "AIApprovalService.requestChanges(key, note, null)"
  }[action];
  await apex(
    `Id key = '${runs[id].final}'; String note = ${text(comment)};
Map<String, Object> shown = (Map<String, Object>) JSON.deserializeUntyped(AIGitPublication.review(key));
String identity = (String) ((Map<String, Object>) shown.get('state')).get('identity');
${action === "approve" ? "Assert.isNull(shown.get('problem'), 'Problem: ' + shown.get('problem'));" : ""}
${call};`
  );
  console.log(id, action);
}

async function report() {
  const ids = Object.keys(runs);
  const rows = await query(
    `SELECT Id, Name, Status__c, Total_Tokens__c, Started_At__c, Completed_At__c, Error_Details__c, Requirement__c, (SELECT Node_Key__c, Node_Type__c, Status__c, Outcome__c, Error_Code__c, Started_At__c, Completed_At__c, Tool_Trace__c FROM AI_Step_Runs__r) FROM AI_Run__c WHERE Id IN (${list(ids.map((i) => runs[i].runId))})`
  );
  const results = [];
  for (const row of rows) {
    const id = byRun(row.Id);
    const steps = row.AI_Step_Runs__r?.records ?? [];
    const spent = (s) =>
      s.Completed_At__c
        ? (new Date(s.Completed_At__c) - new Date(s.Started_At__c)) / 60000
        : 0;
    const waited = steps
      .filter((s) => s.Node_Type__c === "approval")
      .reduce((sum, s) => sum + spent(s), 0);
    const total = row.Completed_At__c
      ? (new Date(row.Completed_At__c) - new Date(row.Started_At__c)) / 60000
      : null;
    // A person had to ask for a correction of the finished proposal.
    const humanFixes = steps.filter(
      (s) =>
        s.Node_Key__c === "final_approval" &&
        /changes/i.test(s.Outcome__c ?? "")
    ).length;
    const missing = [];
    if (row.Status__c === "Completed")
      for (const [file, patterns] of Object.entries(item(id).expect)) {
        const url = `https://raw.githubusercontent.com/kgu2/agentops-sandbox/agentops/${row.Requirement__c}/${row.Id}/force-app/main/default/${file.startsWith("classes/") ? file : `lwc/${file}`}`;
        const reply = await fetch(url);
        const content = reply.ok ? await reply.text() : "";
        for (const p of patterns)
          if (!new RegExp(p).test(content)) missing.push(`${file}: ${p}`);
      }
    results.push({
      id,
      kind: item(id).kind,
      group: item(id).group ?? "fixed",
      run: row.Name,
      status: row.Status__c,
      success: row.Status__c === "Completed" && !missing.length && !humanFixes,
      humanFixes,
      missing,
      failedChecks:
        steps.filter((s) => s.Node_Key__c === "ci" && s.Status__c === "Failed")
          .length +
        Math.max(
          0,
          steps.filter(
            (s) => s.Node_Key__c === "ci" && s.Status__c === "Completed"
          ).length - 1
        ),
      // Problems that the tests found before a person had to decide.
      foundEarly: steps.filter((s) => s.Outcome__c === "Tests failed").length,
      earlyTests: steps
        .filter((s) => s.Node_Key__c === "precheck")
        .map((s) => s.Outcome__c)
        .join(", "),
      secondAttempts: steps.filter((s) =>
        /Second attempt after/.test(s.Tool_Trace__c ?? "")
      ).length,
      tokens: row.Total_Tokens__c,
      minutes: total === null ? null : Math.round((total - waited) * 10) / 10,
      error:
        row.Error_Details__c ??
        steps.find((s) => s.Error_Code__c)?.Error_Code__c ??
        null
    });
  }
  results.sort((a, b) => a.id.localeCompare(b.id));
  writeFileSync(
    join(DIR, "results.json"),
    JSON.stringify(
      { version: SET.version, measured: new Date().toISOString(), results },
      null,
      2
    ) + "\n"
  );
  console.table(
    results.map(({ missing, error, earlyTests, ...r }) => ({
      ...r,
      missing: missing.length,
      error: error?.slice(0, 60)
    }))
  );
}

const [command, ...args] = process.argv.slice(2);
if (command === "start")
  await start(args.length ? args : SET.requirements.map((r) => r.id));
else if (command === "watch") await watch(Number(args[0] ?? 20));
else if (command === "approve")
  await decide(args[0], "approve", args[1] ?? "Reviewed.");
else if (command === "changes") await decide(args[0], "changes", args[1]);
else if (command === "reject") await decide(args[0], "reject", args[1]);
else if (command === "report") await report();
else console.log("Use start, watch, approve, changes, reject or report.");
