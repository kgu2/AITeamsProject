// Exercise the trusted inline runner only. No target scripts, hooks, or package installs.
const { test } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");
const { execFileSync, spawnSync } = require("node:child_process");
const { createHash } = require("node:crypto");
const sandbox = path.resolve(
  process.env.AGENTOPS_SANDBOX || "agentops-sandbox"
);
const yaml = require("js-yaml").load(
  fs.readFileSync(
    path.join(sandbox, ".github/workflows/agentops-inspect.yml"),
    "utf8"
  )
);
const script = yaml.jobs.inspect.steps.find((s) => s.env?.INSPECT).run;
const runner = script
  .split("<<'AGENTOPS_NODE'\n")[1]
  .split("\nAGENTOPS_NODE")[0];
const source = (...args) =>
  execFileSync("git", args, { cwd: sandbox, encoding: "utf8" }).trim();
const base = source("rev-parse", "HEAD");
const hash = (b) => createHash("sha256").update(b).digest("hex");
// The sandbox is a separate checkout. Only execute the reviewed workflow block.
assert.equal(
  hash(script),
  "51b6fa125f5715db1c4ae9f69deff5b06f34433d397ab6d1b12124471631915d",
  "Review changes to the sandbox runner before updating its test pin"
);
const create = (name = "docs/new.md", content = "hello\n") => ({
  operation: "CREATE",
  path: name,
  content,
  originalSha: null
});
function exercise(t, files, options = {}) {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "agentops-check-"));
  const cwd = path.join(tmp, "checkout");
  fs.mkdirSync(cwd);
  t.after(() => {
    assert.equal(
      path.dirname(fs.realpathSync(tmp)),
      fs.realpathSync(os.tmpdir())
    );
    assert.ok(path.basename(tmp).startsWith("agentops-check-"));
    fs.rmSync(tmp, { recursive: true, force: true });
  });
  const env = {
    ...process.env,
    GIT_CONFIG_GLOBAL: path.join(tmp, "none"),
    GIT_CONFIG_NOSYSTEM: "1",
    GIT_ALTERNATE_OBJECT_DIRECTORIES: source(
      "rev-parse",
      "--path-format=absolute",
      "--git-path",
      "objects"
    ),
    GITHUB_EVENT_PATH: path.join(tmp, "event"),
    RUNNER_TEMP: tmp,
    VALID: "yes",
    RUN: "a".repeat(18),
    EXECUTION: "agentops-" + "a".repeat(32),
    EXPECTED: base,
    ACTUAL: base,
    GITHUB_SHA: base,
    GITHUB_REPOSITORY_ID: "14",
    GITHUB_REPOSITORY: "org/demo",
    GITHUB_RUN_ID: "700",
    GITHUB_REF_NAME: "main",
    INSPECT: "success",
    CHECKOUT: "success",
    START: new Date().toISOString()
  };
  const git = (args, input) =>
    execFileSync("git", args, { cwd, env, input, encoding: "utf8" });
  git(["init", "--quiet"]);
  git(["-c", "core.hooksPath=" + tmp, "checkout", "-q", "--detach", base]);
  const originals = {};
  for (const f of files) {
    if (["UPDATE", "DELETE"].includes(f.operation)) {
      f.originalSha =
        options.stale || git(["rev-parse", base + ":" + f.path]).trim();
      originals[f.path] = git(["show", base + ":" + f.path]);
    }
  }
  let raw = JSON.stringify({
    proposal: {
      schemaVersion: "1",
      changeSetId: "demo",
      summary: "Demo",
      tests: "None",
      limitations: "None",
      commitMessage: "Demo",
      files
    },
    evidence: {
      repositoryId: "14",
      baseCommit: options.base || base,
      originals
    }
  });
  if (options.duplicate)
    raw = raw.replace(
      '"schemaVersion":',
      '"schemaVersion":"1","schemaVersion":'
    );
  const inputs = options.inspect
    ? {}
    : {
        source_version: "068" + "a".repeat(15),
        source_hash: options.hash || hash(raw),
        artifact: Buffer.from(raw).toString("base64")
      };
  fs.writeFileSync(env.GITHUB_EVENT_PATH, JSON.stringify({ inputs }));
  if (options.symlink)
    fs.symlinkSync(tmp, path.join(cwd, "escape"), "junction");
  const child = spawnSync(process.execPath, ["--input-type=commonjs"], {
    cwd,
    env,
    input: options.inject ? options.inject(runner) : runner,
    encoding: "utf8"
  });
  const output = (name) =>
    fs.readFileSync(path.join(tmp, "inspection", name), "utf8");
  assert.equal(child.stderr, "");
  assert.equal(child.stdout, "");
  const result = JSON.parse(output("result.json"));
  if (options.error) {
    assert.equal(child.status, 1);
    assert.equal(result.status, "failure");
    if (options.error !== true) assert.equal(result.errorCode, options.error);
    assert.deepEqual(fs.readdirSync(path.join(tmp, "inspection")), [
      "result.json"
    ]);
    assert.ok(!fs.existsSync(path.join(tmp, "outside.txt")));
    return;
  }
  assert.equal(child.status, 0, JSON.stringify(result));
  assert.equal(result.status, "success");
  if (options.inspect) return;
  assert.equal(result.sourceHash, hash(raw));
  assert.equal(result.baseCommit, base);
  const patch = output("implementation.patch");
  assert.equal(output("changes.diff"), patch);
  assert.equal(hash(patch), result.implementationHash);
  assert.deepEqual(
    JSON.parse(output("manifest.json")),
    files.map(({ operation, path }) => ({ operation, path }))
  );
  for (const f of files)
    assert.ok(patch.includes("diff --git a/" + f.path + " b/" + f.path));
  git(["read-tree", base]);
  git(["apply", "--cached", "--whitespace=nowarn", "-"], patch);
  assert.equal(git(["write-tree"]).trim(), result.treeSha);
  for (const f of files) {
    if (f.operation === "DELETE")
      assert.equal(git(["ls-files", "--", f.path]), "");
    else assert.equal(git(["show", ":" + f.path]), f.content);
  }
}
test("inspection only", (t) => exercise(t, [], { inspect: true }));
test("create, update, delete and replay including empty files", (t) =>
  exercise(t, [
    create(),
    create("empty.txt", ""),
    { operation: "UPDATE", path: "README.md", content: "π\r\n$(literal)" },
    {
      operation: "DELETE",
      path: "force-app/main/default/lwc/helloRecord/helloRecord.html",
      content: null
    }
  ]));
for (const name of [
  "../outside.txt",
  "docs/../../outside.txt",
  "/tmp/abs.md",
  "C:\\abs.txt",
  ".github/workflows/run.yml",
  "AGENTS.md"
])
  test("reject " + name, (t) =>
    exercise(t, [create(name)], { error: "RESTRICTED_PATH" })
  );
for (const [name, files, error] of [
  ["duplicate", [create(), create("Docs/NEW.md")], "PATH_CONFLICT"],
  ["parent conflict", [create(), create("docs/new.md/a.md")], "PATH_CONFLICT"],
  ["existing target", [create("README.md")], "FILE_EXISTS"],
  ["bad operation", [{ ...create(), operation: "MOVE" }], "INVALID_OPERATION"],
  ["oversize", [create("a.md", "x".repeat(20001))], "FILE_TOO_LARGE"],
  [
    "too many",
    Array.from({ length: 6 }, (_, i) => create(i + ".md")),
    "INVALID_ARTIFACT"
  ],
  ["sensitive content", [create("a.md", "password=example")], "INVALID_CONTENT"]
])
  test(name, (t) => exercise(t, files, { error }));
test("symlink escape", (t) =>
  exercise(t, [create("escape/outside.txt")], { symlink: true, error: true }));
test("duplicate JSON fields", (t) =>
  exercise(t, [create()], { duplicate: true, error: "DUPLICATE_KEY" }));
test("invalid SHA syntax", (t) =>
  exercise(t, [create()], { base: "refs/heads/main", error: "BASE_MISMATCH" }));
test("transport size", (t) =>
  exercise(
    t,
    [
      create("a.md", "x".repeat(16000)),
      create("b.md", "x".repeat(16000)),
      create("c.md", "x".repeat(16000))
    ],
    { error: "ARTIFACT_MISMATCH" }
  ));
test("no-op update", (t) =>
  exercise(
    t,
    [
      {
        operation: "UPDATE",
        path: "README.md",
        content: execFileSync("git", ["show", base + ":README.md"], {
          cwd: sandbox,
          encoding: "utf8"
        })
      }
    ],
    { error: "ORIGINAL_MISMATCH" }
  ));
test("wrong base", (t) =>
  exercise(t, [create()], { base: "b".repeat(40), error: "BASE_MISMATCH" }));
test("wrong hash", (t) =>
  exercise(t, [create()], {
    hash: "b".repeat(64),
    error: "ARTIFACT_MISMATCH"
  }));
test("stale blob", (t) =>
  exercise(t, [{ operation: "DELETE", path: "README.md" }], {
    stale: "c".repeat(40),
    error: "ORIGINAL_MISMATCH"
  }));
test("failed second write", (t) =>
  exercise(t, [create(), create("second.txt")], {
    error: "APPLY_FAILED",
    inject: (s) =>
      s.replace(
        "fs.writeFileSync(f.path,",
        "if (f.path === 'second.txt') throw Error(); fs.writeFileSync(f.path,"
      )
  }));
test("unexpected extra file", (t) =>
  exercise(t, [create()], {
    error: "UNEXPECTED_CHANGE",
    inject: (s) =>
      s.replace(
        "const actual = snapshot();",
        "fs.writeFileSync('stray.txt','oops'); const actual = snapshot();"
      )
  }));
test("corrupted replay", (t) =>
  exercise(t, [create()], {
    error: "REPLAY_FAILED",
    inject: (s) => s.replace("git(['apply',", "patch.fill(0);git(['apply',")
  }));
