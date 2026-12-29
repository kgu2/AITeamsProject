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
