// Keeps the agents in the org and in config/agents.json the same.
//   node scripts/agents.mjs check    list the differences, change nothing
//   node scripts/agents.mjs create   create agents that are missing in the org
//   node scripts/agents.mjs update   copy the file to the org, also over existing agents
//   node scripts/agents.mjs pull     copy the org to the file, then review it in git
// Add the org alias as the last word. The default is agentops-dev.
import { exec } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { promisify } from "node:util";

const run = promisify(exec);
const FILE = join(import.meta.dirname, "..", "config", "agents.json");
const [command, org = process.env.AGENTOPS_ORG || "agentops-dev"] =
  process.argv.slice(2);
// Long texts are stored as lists of lines, so that git shows what changed.
const LINES = ["System_Prompt__c", "User_Prompt_Template__c"];
const FIELDS = [
  "Name",
  "Agent_Key__c",
  "Agent_Role__c",
  "Description__c",
  "Is_Active__c",
  "Provider__c",
  "Model__c",
  "Max_Output_Tokens__c",
  "Output_Format__c",
  "Output_Schema__c",
  "Tool_Configuration__c",
  ...LINES
];

async function sf(kind, text) {
  const folder = mkdtempSync(join(tmpdir(), "agents-"));
  const file = join(folder, "input.txt");
  writeFileSync(file, text);
  if (!/^[\w.@-]+$/.test(org)) throw new Error("Unexpected org alias");
  try {
    const reply = await run(`sf ${kind} -o ${org} --file "${file}" --json`, {
      maxBuffer: 64e6
    }).catch((error) => error);
    if (!reply.stdout) throw reply;
    const data = JSON.parse(reply.stdout);
    if (data.status) throw new Error(data.message);
    return data.result;
  } finally {
    rmSync(folder, { recursive: true });
  }
}

// Line ends and trailing spaces are not differences.
const tidy = (value) =>
  typeof value === "string"
    ? value
        .replace(/\r\n?/g, "\n")
        .replace(/[ \t]+$/gm, "")
        .trim()
    : (value ?? null);
function simple(record) {
  const agent = {};
  for (const field of FIELDS) {
    const value = tidy(record[field]);
    if (value === null || value === "") continue;
    if (LINES.includes(field)) agent[field] = value.split("\n");
    else if (field === "Tool_Configuration__c")
      agent[field] = JSON.parse(value);
    else agent[field] = value;
  }
  return agent;
}
function toRecord(agent) {
  const record = {};
  for (const field of FIELDS) {
    const value = agent[field] ?? null;
    if (LINES.includes(field)) record[field] = value?.join("\n") ?? null;
    else if (field === "Tool_Configuration__c")
      record[field] = value && JSON.stringify(value);
    else record[field] = value;
  }
  return record;
}

const fromOrg = async () =>
  (
    await sf(
      "data query",
      `SELECT ${FIELDS.join(", ")} FROM AI_Agent__c WHERE Agent_Key__c != NULL ORDER BY Agent_Key__c`
    )
  ).records.map(simple);
const fromFile = () => JSON.parse(readFileSync(FILE, "utf8"));

function differences(file, live) {
  const found = [];
  for (const agent of file) {
    const other = live.find((a) => a.Agent_Key__c === agent.Agent_Key__c);
    if (!other) {
      found.push({ key: agent.Agent_Key__c, problem: "missing in the org" });
      continue;
    }
    for (const field of FIELDS)
      if (JSON.stringify(agent[field]) !== JSON.stringify(other[field]))
        found.push({
          key: agent.Agent_Key__c,
          problem: `${field} differs`,
          file: JSON.stringify(agent[field])?.slice(0, 160),
          org: JSON.stringify(other[field])?.slice(0, 160)
        });
  }
  for (const other of live)
    if (!file.some((a) => a.Agent_Key__c === other.Agent_Key__c))
      found.push({ key: other.Agent_Key__c, problem: "only in the org" });
  return found;
}

// Runs as the user with normal field security. Agent_Key__c identifies a record.
async function write(agents) {
  if (!agents.length) return;
  const json = JSON.stringify(agents.map(toRecord))
    .replaceAll("\\", "\\\\")
    .replaceAll("'", "\\'");
  const result = await sf(
    "apex run",
    `List<AI_Agent__c> agents = new List<AI_Agent__c>();
for (Object item : (List<Object>) JSON.deserializeUntyped('${json}')) {
  AI_Agent__c agent = new AI_Agent__c();
  for (String field : ((Map<String, Object>) item).keySet())
    agent.put(field, ((Map<String, Object>) item).get(field));
  agents.add(agent);
}
Database.upsert(agents, AI_Agent__c.Agent_Key__c, true, AccessLevel.USER_MODE);`
  );
  if (!result.success)
    throw new Error(result.exceptionMessage || result.compileProblem);
}

if (!["check", "create", "update", "pull"].includes(command)) {
  console.log("Use check, create, update or pull.");
  process.exit(2);
}
const live = await fromOrg();
if (command === "pull") {
  writeFileSync(FILE, JSON.stringify(live, null, 2) + "\n");
  console.log(`Saved ${live.length} agents. Review the change in git.`);
} else {
  const file = fromFile();
  const before = differences(file, live);
  if (command === "check") {
    for (const d of before) console.log(d);
    console.log(
      before.length ? `${before.length} differences` : "No difference"
    );
    process.exitCode = before.length ? 1 : 0;
  } else {
    const chosen = before
      .filter(
        (d) =>
          d.problem === "missing in the org" ||
          (command === "update" && d.problem !== "only in the org")
      )
      .map((d) => d.key);
    const agents = file.filter((a) => chosen.includes(a.Agent_Key__c));
    await write(agents);
    console.log(
      agents.length
        ? `Saved: ${agents.map((a) => a.Agent_Key__c).join(", ")}`
        : "Nothing to do"
    );
  }
}
