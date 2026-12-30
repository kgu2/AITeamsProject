import { createNode, replaceNode, references } from "../definition";
it("keeps publication and context references stable across renames", () => {
  const pub = createNode("publishChanges", []);
  const pr = createNode("createPullRequest", [pub]);
  expect(pr.config.draft).toBe(true);
  pr.config.sourceNodeId = pub.id;
  pr.config.contextNodeIds = ["qa"];
  const graph = { nodes: [pub, pr, { id: "qa", type: "agent" }] };
  expect(references(graph, "qa")).toEqual([pr]);
  expect(references(graph, pub.id)).toEqual([pr]);
  const renamed = replaceNode(graph, 0, { ...pub, id: "published" });
  expect(
    replaceNode(renamed, 2, { id: "quality", type: "agent" }).nodes[1].config
  ).toEqual({
    sourceNodeId: "published",
    contextNodeIds: ["quality"],
    draft: true
  });
});

it("renames CI dependencies without changing monitoring mode", () => {
  const pub = createNode("publishChanges", []),
    pr = createNode("createPullRequest", [pub]),
    ci = createNode("runAutomatedTests", [pub, pr]);
  ci.config.sourceNodeId = pub.id;
  ci.config.pullNodeId = pr.id;
  const graph = { nodes: [pub, pr, ci] };
  expect(references(graph, pr.id)).toContain(ci);
  const renamed = replaceNode(graph, 1, { ...pr, id: "pull" });
  expect(renamed.nodes[2].config).toEqual({
    sourceNodeId: pub.id,
    pullNodeId: "pull",
    mode: "MONITOR_EXISTING_RUN"
  });
});

it("retains the remediation analyst when renaming a review step", () => {
  const ci = createNode("runAutomatedTests", []);
  ci.config.analysisNodeId = "assessment";
  ci.config.failurePolicy = "START_REMEDIATION";
  const graph = { nodes: [{ id: "assessment", type: "agent" }, ci] };
  expect(references(graph, "assessment")).toContain(ci);
  expect(
    replaceNode(graph, 0, { id: "quality", type: "agent" }).nodes[1].config
      .analysisNodeId
  ).toBe("quality");
});
