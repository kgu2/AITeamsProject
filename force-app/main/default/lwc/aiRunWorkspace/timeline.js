export const stamp = (value) =>
  (value ? new Date(value).toLocaleString() : "—");
export const elapsed = (row, active) =>
  (row.Started_At__c && (row.Completed_At__c || active)
    ? Math.max(
        0,
        Math.floor(
          ((row.Completed_At__c
            ? Date.parse(row.Completed_At__c)
            : Date.now()) -
            Date.parse(row.Started_At__c)) /
            1000
        )
      ) + " s"
    : "—");
export const version = (row) =>
  (row.Workflow__r?.Name || "Workflow") +
  " · v" +
  (row.Workflow__r?.Version__c ?? "—");
export function usage(row) {
  const unknown =
    row.Node_Type__c === "agent" &&
    row.Status__c !== "Completed" &&
    !row.Total_Tokens__c;
  return ["Input", "Output", "Total"]
    .map(
      (label) =>
        label +
        " " +
        (unknown ? "unknown" : (row[label + "_Tokens__c"] ?? "unknown"))
    )
    .join(" · ");
}
export function timeline(data, plan) {
  const { run, attempts, phase } = data;
  const active = ["In Progress", "Waiting for Approval"].includes(
    run.Status__c
  );
  const nodes = new Map(plan.nodes.map((n) => [n.id, n]));
  const groups = new Map(),
    visited = new Set();
  for (const a of [...attempts].reverse()) {
    const id = a.Node_Key__c,
      key = a.Sequence__c + "-" + id;
    visited.add(id);
    const node = nodes.get(id);
    const group = groups.get(key) || {
      key,
      id,
      label: node?.label || id,
      type: a.Node_Type__c,
      agent: node?.agent,
      seq: a.Sequence__c,
      items: [],
      Started_At__c: a.Started_At__c
    };
    const revision = a.Execution_Key__c?.match(/:revision:(\d+)$/)?.[1];
    if (a.Node_Type__c === "agent") {
      group.label = (node?.label || id) + (revision ? " · Revision " + revision : " · Initial execution");
    }
    if (a.Node_Type__c === "approval") {
      group.label = (node?.label || id) + (a.Status__c === "Waiting for Approval" ? " · Current review" : " · Review history");
    }
    const isCurrent = active && id === run.Current_Node_Key__c &&
      a.Sequence__c === run.Completed_Steps__c + 1;
    const retry = isCurrent && a.Next_Retry_At__c;
    const status = retry
      ? "Retrying"
      : isCurrent && a.Status__c === "Queued" && phase === "Running"
        ? "Dispatched"
        : a.Status__c;
    group.status = status;
    group.outcome = retry ? "Awaiting retry" : a.Outcome__c || "—";
    group.count = a.Attempt_Number__c;
    group.Completed_At__c = a.Completed_At__c;
    group.span =
      stamp(group.Started_At__c) +
      " → " +
      stamp(a.Completed_At__c) +
      " · " +
      elapsed(group, isCurrent);
    group.items.push({
      ...a,
      title: "Attempt " + a.Attempt_Number__c + (a.Attempt_Number__c > 1 ? " · Technical retry" : "") + " · " + a.Status__c,
      usage: usage(a),
      span:
        stamp(a.Started_At__c) +
        " → " +
        stamp(a.Completed_At__c) +
        " · " +
        elapsed(a, isCurrent),
      retryAt: stamp(a.Next_Retry_At__c),
      category: a.Is_Retryable__c
        ? "Transient · retry eligible"
        : "Not retryable"
    });
    groups.set(key, group);
  }
  const possible = new Set();
  function visit(id) {
    if (!id || possible.has(id)) return;
    possible.add(id);
    nodes.get(id)?.targets?.forEach(visit);
  }
  if (active) visit(run.Current_Node_Key__c);
  const remaining = plan.nodes
    .filter((n) => !visited.has(n.id))
    .map((n) => ({
      ...n,
      state:
        n.id === run.Current_Node_Key__c && active
          ? "Pending · " + phase
          : possible.has(n.id)
            ? "Possible future"
            : data.truncated
              ? "Outside window or unvisited"
              : "Unvisited"
    }));
  return { groups: [...groups.values()], remaining };
}
