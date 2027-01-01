// Lists the Apex tests that use the changed classes, so that a small change
// does not need the full regression. A full run saves about 450 Files and the
// org allows 2,500 a day, shared with the agents.
//
//   node scripts/related-tests.mjs              changes since the last commit
//   node scripts/related-tests.mjs AIChangeSet  the named classes
//   node scripts/related-tests.mjs --run        also runs them in agentops-dev
//
// Run the full regression before a release. This selection follows direct
// references only.
import { execFileSync, execSync } from "node:child_process";
import { readdirSync, readFileSync } from "node:fs";
import { basename, join } from "node:path";

const folder = "force-app/main/default/classes";
const names = readdirSync(folder)
  .filter((file) => file.endsWith(".cls"))
  .map((file) => basename(file, ".cls"));
const source = new Map(
  names.map((name) => [name, readFileSync(join(folder, `${name}.cls`), "utf8")])
);
const tests = names.filter((name) => /^\s*@IsTest/im.test(source.get(name)));

const args = process.argv.slice(2).filter((value) => value !== "--run");
const git = (...options) =>
  execFileSync("git", options, {
    encoding: "utf8",
    stdio: ["ignore", "pipe", "ignore"]
  }).split("\n");
const changed = args.length
  ? args
  : [
      ...git("diff", "--name-only", "HEAD", "--", folder),
      ...git("ls-files", "--others", "--exclude-standard", folder)
    ]
      .filter((file) => file.endsWith(".cls"))
      .map((file) => basename(file, ".cls"));
const unknown = changed.filter((name) => !source.has(name));
if (unknown.length) {
  console.error(`Unknown class: ${unknown.join(", ")}`);
  process.exit(1);
}

const selected = tests.filter((test) =>
  changed.some(
    (name) =>
      name === test || new RegExp(`\\b${name}\\b`, "i").test(source.get(test))
  )
);
if (!selected.length) {
  console.log("No related tests.");
  process.exit(0);
}
console.log(
  `${selected.length} of ${tests.length} test classes:\n${selected.join("\n")}`
);
if (process.argv.includes("--run"))
  execSync(
    `sf apex run test -o agentops-dev --wait 30 -r human ${selected
      .map((name) => `--class-names ${name}`)
      .join(" ")}`,
    { stdio: "inherit" }
  );
