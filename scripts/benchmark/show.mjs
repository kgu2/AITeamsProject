// Prints one saved proposal and the agents' verdicts for the final review.
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { objection } from "../../force-app/main/default/lwc/aiBuildApproval/verdict.js";
const dir = process.env.BENCHMARK_DIR || join(import.meta.dirname, "work");
for (const id of process.argv.slice(2)) {
  const read = (name) => readFileSync(join(dir, id, name), "utf8");
  const change = JSON.parse(read("developer.txt"));
  const files = (change.proposal ?? change).files;
  console.log(`\n######## ${id}`);
  for (const f of files)
    console.log(`\n=== ${f.operation} ${f.path}\n${f.content ?? ""}`);
  for (const name of ["qa", "code_reviewer"])
    console.log(
      `\n--- ${name}: ${objection(read(`${name}.txt`)) ?? "no objection"}`
    );
}
