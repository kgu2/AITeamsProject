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
const source = (...args) =>
  execFileSync("git", args, { cwd: sandbox, encoding: "utf8" }).trim();
// The newest fetched workflow, tested on a fixed commit without real components.
const yaml = require("js-yaml").load(
  source("show", "origin/main:.github/workflows/agentops-inspect.yml")
);
const script = yaml.jobs.inspect.steps.find((s) => s.env?.INSPECT).run;
const runner = script
  .split("<<'AGENTOPS_NODE'\n")[1]
  .split("\nAGENTOPS_NODE")[0];
const base = source("rev-parse", "99dcc61");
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
  return { tmp, env, patch, result };
}
// Reuse the real patch generator, then replay in a second checkout.
// Docker isn't required locally. Substitute fixed child fixtures at the process
// boundary; never execute scripts or dependencies from the project on the host.
const validationScript = yaml.jobs.inspect.steps.find(
  (s) => s.name === "Validate verified implementation"
).run;
assert.equal(
  hash(validationScript),
  "4a6082b6ca821df1cef4f5bc28ce4aab45cdf6f8ee4775e3c1569304459918dc"
);
const validator = validationScript
  .split("<<'VALIDATION_NODE'\n")[1]
  .split("\nVALIDATION_NODE")[0];
function checkValidation(
  t,
  keys,
  scenario = "ok",
  moduleName = "probe.test.js"
) {
  const { tmp, env, patch, result } = exercise(t, [
    create(
      moduleName,
      scenario.startsWith("qa")
        ? "module.exports = n => n + 1;\n"
        : scenario === "invalid"
          ? "const = ;"
          : "const ok = 1;\n"
    )
  ]);
  delete env.NODE_TEST_CONTEXT;
  const cwd = path.join(tmp, "second");
  fs.mkdirSync(cwd);
  const run = (args) => execFileSync("git", args, { env, cwd, stdio: "pipe" });
  run(["init", "-q"]);
  run(["-c", "core.hooksPath=" + tmp, "checkout", "-q", "--detach", base]);
  const plan = {
    versionId: "068" + "a".repeat(15),
    stepId: "b".repeat(18),
    implementationHash: scenario === "hash" ? "a".repeat(64) : hash(patch),
    treeSha: scenario === "tree" ? "f".repeat(40) : result.treeSha,
    repositoryId: "14",
    baseCommit: base,
    operations: keys
  };
  let tests;
  if (scenario.startsWith("qa")) {
    const raw = JSON.stringify({
      schemaVersion: "1",
      files: [
        {
          operation:
            scenario === "qaUpdate"
              ? "UPDATE"
              : scenario === "qaDelete"
                ? "DELETE"
                : "CREATE",
          path:
            scenario === "qaEscape" ? "../verified/probe.js" : "qa/TC1.json",
          content: JSON.stringify({
            caseId: "TC1",
            operation: "qa1",
            modulePath:
              scenario === "qaWrongTarget" ? "jest.config.js" : "probe.js",
            inputJson: "[2]",
            expectedJson: scenario === "qaFail" ? "4" : "3",
            capability: scenario === "qaBrowser" ? "browser" : "module"
          })
        }
      ]
    });
    tests = Buffer.from(raw).toString("base64");
    Object.assign(plan, {
      testVersion: "068" + "t".repeat(15),
      planVersion: "068" + "p".repeat(15),
      testHash: scenario === "qaHash" ? "0".repeat(64) : hash(raw),
      planHash: hash("plan")
    });
  }
  const validation = JSON.stringify({
    plan,
    tests,
    patch: Buffer.from(patch).toString("base64")
  });
  fs.writeFileSync(
    env.GITHUB_EVENT_PATH,
    JSON.stringify({ inputs: { validation } })
  );
  const resultFile = path.join(tmp, "inspection", "result.json");
  fs.writeFileSync(
    resultFile,
    JSON.stringify({
      status: "success",
      checkedOutSha: base,
      runId: env.RUN,
      correlation: env.EXECUTION,
      repository: env.GITHUB_REPOSITORY,
      workflowRunId: "702"
    })
  );
  fs.writeFileSync(
    path.join(cwd, "safe.test.cjs"),
    "require('node:test')('sample',()=>{require('node:assert/strict').equal(1," +
      (scenario === "failedTest" ? "2" : "1") +
      ")});"
  );
  const fixture = [
    "const scenario=" + JSON.stringify(scenario) + ";",
    "const original=capture;",
    "const config=read;",
    "read=name=>name==='package.json'? JSON.stringify({scripts:{build:'untrusted',lint:'untrusted'}}):config(name);",
    "capture=async(program,args,ms)=>{",
    "if(program!=='docker')throw Error();",
    "if(args[0]==='pull'||args[0]==='rm')return {code:0};",
    "must(args.includes('--network=none') && args.includes('--read-only') && args.includes('--user=1000:1000') && !args.includes('--privileged'));",
    "must(!args.join(' ').includes('untrusted') && !args.join(' ').includes('GITHUB_'));",
    "if(scenario==='timeout')return original(process.execPath,['-e','setTimeout(()=>{},5000)'],30);",
    "if(scenario==='infra')return {code:125};",
    "if(scenario==='qaSilent')return original(process.execPath,['-e','process.exit(0)'],ms);",
    "if(scenario==='qaRedact')return original(process.execPath,['-e',\"console.log('Authorization: Bearer fake')\"],ms);",
    "if(scenario==='streams')return original(process.execPath,['-e',\"console.log('a '.repeat(6000));console.error('Authorization: Bearer fake')\"],ms);",
    "if(args.includes('--test-reporter=junit'))return original(process.execPath,['--test','--test-reporter=junit','safe.test.cjs'],ms);",
    "if(args.includes('build'))return original(process.execPath,['-e','process.exit(2)'],ms);",
    "if(args.includes(probe)){must(args.at(-2)==='probe.js' && args.at(-1)==='[2]');must(fs.readFileSync(path.join(source,'probe.js'),'utf8')==='module.exports = n => n + 1;\\n');must(fs.existsSync(path.join(root,'qa','TC1.json'))&&!fs.existsSync(path.join(source,'qa','TC1.json')));return original(process.execPath,['-e',probe,'--',path.join(source,'probe.js'),'[2]'],ms);}",
    "must(args.includes(syntax));",
    "return original(process.execPath,['-e', 'process.chdir('+JSON.stringify(source)+');'+syntax],ms);",
    "};",
    "main();"
  ].join("\n");
  const child = spawnSync(process.execPath, ["--input-type=commonjs"], {
    env,
    cwd,
    input: validator.replace(/main\(\);\s*$/, () => fixture),
    encoding: "utf8",
    timeout: 20000
  });
  assert.equal(child.stdout, "");
  assert.equal(child.stderr, "");
  const evidence = JSON.parse(fs.readFileSync(resultFile));
  assert.equal(child.status, evidence.status === "success" ? 0 : 1);
  if (scenario.startsWith("qa")) {
    assert.equal(
      fs.readFileSync(path.join(tmp, "verified", "probe.js"), "utf8"),
      "module.exports = n => n + 1;\n"
    );
    assert.equal(evidence.validation.implementationHash, hash(patch));
    assert.equal(evidence.validation.baseCommit, base);
  }
  if (evidence.validation) {
    assert.equal(evidence.validation.versionId, plan.versionId);
    assert.deepEqual(
      evidence.validation.operations.map((r) => r.operation),
      keys
    );
  }
  return evidence;
}
for (const [scenario, expected] of [
  ["qaPass", "passed"],
  ["qaFail", "failed"],
  ["qaBrowser", "unsupported"],
  ["qaEscape", "infrastructure"],
  ["qaUpdate", "infrastructure"],
  ["qaWrongTarget", "infrastructure"],
  ["qaDelete", "infrastructure"],
  ["qaSilent", "infrastructure"],
  ["qaRedact", "infrastructure"],
  ["qaHash", "infrastructure"]
]) {
  test("Independent QA " + scenario, (t) => {
    const keys = expected === "infrastructure" ? ["qa1"] : ["syntax", "qa1"];
    const r = checkValidation(t, keys, scenario, "probe.js");
    const op = r.validation.operations.at(-1);
    assert.equal(op.status, expected, JSON.stringify(r));
    assert.equal(r.status, expected === "passed" ? "success" : "failure");
    if (keys.length > 1) {
      assert.equal(r.validation.operations[0].status, "passed");
      assert.equal(r.validation.testVersion, "068" + "t".repeat(15));
      if (expected !== "unsupported") {
        assert.equal(op.stdout, "3");
        t.diagnostic(
          JSON.stringify({
            fixture: scenario,
            base: r.validation.baseCommit,
            patch: r.validation.implementationHash,
            tests: r.validation.testHash,
            syntax: r.validation.operations[0].status,
            expected: scenario === "qaFail" ? 4 : 3,
            actual: op.stdout,
            verdict: op.status
          })
        );
      }
    }
  });
}
test("fresh production module revision fixes syntax on the same base", (t) => {
  const first = checkValidation(t, ["syntax"], "invalid", "probe.js");
  const op = first.validation.operations[0];
  assert.equal(op.status, "failed");
  assert.match(op.stderr, /SyntaxError probe\.js:1/);
  assert.doesNotMatch(op.stderr, /const =/);
  assert.equal(op.truncated, false);
  const revised = checkValidation(t, ["syntax"], "ok", "probe.js");
  assert.equal(revised.status, "success");
  assert.equal(first.validation.baseCommit, revised.validation.baseCommit);
  assert.notEqual(
    first.validation.implementationHash,
    revised.validation.implementationHash
  );
});
test("syntax diagnostics still redact sensitive filenames", (t) => {
  const result = checkValidation(t, ["syntax"], "invalid", "bearerExample.js");
  const op = result.validation.operations[0];
  assert.equal(op.status, "failed");
  assert.equal(op.stderr, "[redacted]\n");
});
test("verified reconstruction, syntax and unit evidence", (t) => {
  const r = checkValidation(t, ["syntax", "unit"]);
  assert.equal(r.status, "success", JSON.stringify(r));
  assert.equal(r.validation.operations[0].exitCode, 0);
  assert.match(r.validation.operations[1].junit, /<testcase/);
});
for (const [name, key, scenario, status] of [
  ["patch digest mismatch", "syntax", "hash", "infrastructure"],
  ["wrong reconstructed tree", "syntax", "tree", "infrastructure"],
  ["invalid syntax", "syntax", "invalid", "failed"],
  ["failed build", "build", "build", "failed"],
  ["failed unit test", "unit", "failedTest", "failed"],
  ["process deadline", "lint", "timeout", "timeout"],
  ["missing executable", "lint", "infra", "infrastructure"],
  ["no approved Salesforce environment", "apex", "ok", "unsupported"],
  ["undiscovered analysis command", "analyze", "ok", "unsupported"]
])
  test(name, (t) => {
    const r = checkValidation(t, [key], scenario);
    assert.equal(r.status, "failure");
    assert.equal(r.validation.operations[0].status, status, JSON.stringify(r));
  });
test("no command input", (t) => {
  const r = checkValidation(t, ["npm run build"]);
  assert.equal(r.status, "failure");
  assert.equal(r.validation, undefined);
});
test("bounded and filtered streams", (t) => {
  const op = checkValidation(t, ["lint"], "streams").validation.operations[0];
  assert.equal(op.truncated, true);
  assert.equal(op.stdout.length, 1200);
  assert.equal(op.stderr, "[redacted]\n");
});
test("missing lockfile blocks dependent operation", (t) => {
  const r = checkValidation(t, ["install", "unit", "syntax"]);
  assert.equal(r.errorCode, "VALIDATION_INCOMPLETE");
  assert.deepEqual(
    r.validation.operations.map((x) => x.status),
    ["unsupported", "skipped", "passed"]
  );
});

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
