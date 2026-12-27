{
  "schemaVersion": 1,
  "startNode": "start",
  "nodes": [
    {
      "id": "start",
      "type": "start",
      "label": "Start",
      "transitions": {
        "success": "ba"
      }
    },
    {
      "id": "ba",
      "type": "agent",
      "label": "Business Analyst",
      "agentKey": "business_analyst",
      "config": {},
      "transitions": {
        "success": "architect",
        "failure": "failed"
      }
    },
    {
      "id": "architect",
      "type": "agent",
      "label": "Solution Architect",
      "agentKey": "solution_architect",
      "config": {},
      "transitions": {
        "success": "completed",
        "failure": "failed"
      }
    },
    {
      "id": "completed",
      "type": "end",
      "label": "Completed",
      "outcome": "Completed"
    },
    {
      "id": "failed",
      "type": "end",
      "label": "Failed",
      "outcome": "Failed"
    }
  ]
}
