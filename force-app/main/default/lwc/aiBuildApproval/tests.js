// Plain words for the checks that ran on the code before the approval.
const NAMES = { install: "Preparation", lint: "Code rules", unit: "Tests" };

export function testResult(gate, checks) {
  const failed = gate.status === "Tests failed";
  if (gate.status === "Tests passed" || failed) {
    const ran = checks.filter((c) => c.source === "Checks before approval");
    return {
      failed,
      css: failed ? "tests failed" : "tests passed",
      title: failed
        ? "Automatic tests: problems found"
        : "Automatic tests: passed",
      lines: ran
        // The preparation only matters when it went wrong.
        .filter((c) => c.name !== "install" || c.status !== "passed")
        .map((c) => ({
          key: c.id,
          text: `${NAMES[c.name] || c.name}: ${c.detail || c.status}`
        }))
    };
  }
  return {
    failed: false,
    css: "tests",
    title: "Automatic tests: did not run",
    lines: [
      {
        key: "reason",
        text: `${gate.detail || "The check was skipped."} They run again on the pull request.`
      }
    ]
  };
}
