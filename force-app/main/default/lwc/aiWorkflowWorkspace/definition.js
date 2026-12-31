export const names = {
  start: ["success"],
  agent: ["success", "failure"],
  decision: ["match", "otherwise"],
  approval: ["approved"],
  runAutomatedTests: ["success"],
  publishChanges: ["success"],
  createPullRequest: ["success"],
  end: []
};
export const blank = () => ({ schemaVersion: 1, startNode: "", nodes: [] });
export const format = (value) => JSON.stringify(value, null, 2);
export const isObject = (value) =>
  value !== null && typeof value === "object" && !Array.isArray(value);
export function read(source) {
  const graph = JSON.parse(source);
  if (
    !isObject(graph) ||
    !Array.isArray(graph.nodes) ||
    typeof graph.startNode !== "string" ||
    graph.schemaVersion !== 1
  )
    throw new Error("Expected schemaVersion 1, startNode and a nodes array.");
  const ids = new Set();
  for (const n of graph.nodes) {
    if (
      !isObject(n) ||
      typeof n.id !== "string" ||
      !n.id.trim() ||
      n.id !== n.id.trim() ||
      n.id.length > 100 ||
      ids.has(n.id) ||
      typeof n.type !== "string"
    )
      throw new Error(
        "Give each node a unique ID of 1–100 characters and a type."
      );
    ids.add(n.id);
    if (
      (n.config !== undefined && !isObject(n.config)) ||
      (n.transitions !== undefined &&
        (!isObject(n.transitions) ||
          Object.values(n.transitions).some((v) => typeof v !== "string")))
    )
      throw new Error(
        "Check configuration and named transitions for " + n.id + "."
      );
    for (const field of ["label", "agentKey", "outcome"])
      if (n[field] != null && typeof n[field] !== "string")
        throw new Error("Expected text for " + field + ".");
  }
  return graph;
}
function routes(n) {
  return isObject(n.config?.feedbackTargets)
    ? Object.values(n.config.feedbackTargets)
    : [];
}
export function createNode(type, nodes) {
  let id = type,
    index = 1;
  const ids = new Set(nodes.map((node) => node.id));
  for (const n of nodes)
    if (n.type === "approval" || n.type === "runAutomatedTests") {
      ids.add(n.config?.revisionTargetNodeId);
      ids.add(n.config?.changeSetSourceNodeId);
      ids.add(n.config?.qaSourceNodeId);
    }
  for (const n of nodes) for (const target of routes(n)) ids.add(target);
  while (ids.has(id)) id = type + "_" + ++index;
  const node = {
    id,
    type,
    label: type[0].toUpperCase() + type.slice(1),
    transitions: {}
  };
  if (type === "publishChanges") {
    node.label = "Publish Approved Changes";
    node.config = {};
  }
  if (type === "runAutomatedTests") {
    node.label = "Run Automated Tests";
    node.config = { mode: "MONITOR_EXISTING_RUN" };
  }
  if (type === "createPullRequest") {
    node.label = "Create Pull Request";
    node.config = { draft: true };
  }
  if (type === "end") node.outcome = "Completed";
  if (type === "decision")
    node.config = {
      path: "requirement.priority",
      operator: "equals",
      value: "High"
    };
  if (type === "approval") {
    node.label = "Human Approval";
    node.config = { assignment: "runInitiator", instructions: "" };
  }
  return node;
}
export function references(graph, id) {
  return graph.nodes.filter(
    (n) =>
      n.id !== id &&
      (n.config?.analysisNodeId === id ||
        n.config?.pullNodeId === id ||
        n.config?.sourceNodeId === id ||
        n.config?.contextNodeIds?.includes(id) ||
        Object.values(n.transitions || {}).includes(id) ||
        (n.type === "approval" && n.config?.revisionTargetNodeId === id) ||
        n.config?.changeSetSourceNodeId === id ||
        n.config?.qaSourceNodeId === id ||
        routes(n).includes(id) ||
        (n.type === "decision" &&
          n.config?.path === "outputs." + id + ".outcome"))
  );
}
export function replaceNode(graph, index, next) {
  const old = graph.nodes[index];
  if (
    !next.id.trim() ||
    next.id !== next.id.trim() ||
    next.id.length > 100 ||
    graph.nodes.some((n, i) => i !== index && n.id === next.id)
  )
    throw new Error("Enter a unique node ID without surrounding spaces.");
  const renamed = old.id !== next.id;
  const startNode =
    graph.startNode === old.id
      ? next.type === "start"
        ? next.id
        : ""
      : graph.startNode || (next.type === "start" ? next.id : "");
  const nodes = graph.nodes.map((item, i) => {
    const n = i === index ? next : item;
    if (!renamed) return n;
    const copy = { ...n };
    if (n.config?.analysisNodeId === old.id)
      copy.config = { ...n.config, analysisNodeId: next.id };
    if (n.config?.pullNodeId === old.id)
      copy.config = { ...n.config, pullNodeId: next.id };
    if (n.config?.sourceNodeId === old.id)
      copy.config = { ...n.config, sourceNodeId: next.id };
    if (n.config?.contextNodeIds?.includes(old.id))
      copy.config = {
        ...copy.config,
        contextNodeIds: n.config.contextNodeIds.map((k) => {
          return k === old.id ? next.id : k;
        })
      };
    if (n.transitions)
      copy.transitions = Object.fromEntries(
        Object.entries(n.transitions).map(([name, target]) => [
          name,
          target === old.id ? next.id : target
        ])
      );
    if (
      n.type === "decision" &&
      n.config?.path === "outputs." + old.id + ".outcome"
    ) {
      if (!/^[A-Za-z0-9_-]+$/.test(next.id))
        throw new Error(
          "Decision references require letters, digits, underscores or hyphens."
        );
      copy.config = { ...n.config, path: "outputs." + next.id + ".outcome" };
    }
    if (n.type === "approval" && n.config?.revisionTargetNodeId === old.id)
      copy.config = { ...n.config, revisionTargetNodeId: next.id };
    if (n.config?.qaSourceNodeId === old.id)
      copy.config = { ...copy.config, qaSourceNodeId: next.id };
    if (n.config?.changeSetSourceNodeId === old.id)
      copy.config = { ...copy.config, changeSetSourceNodeId: next.id };
    if (routes(n).includes(old.id))
      copy.config = {
        ...copy.config,
        feedbackTargets: Object.fromEntries(
          Object.entries(n.config.feedbackTargets).map(([kind, target]) => [
            kind,
            target === old.id ? next.id : target
          ])
        )
      };
    return copy;
  });
  return { ...graph, startNode, nodes };
}
