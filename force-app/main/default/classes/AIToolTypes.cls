public with sharing class AIToolTypes {
  public class ToolException extends Exception {
  }
  public class Definition {
    public String name;
    public String description;
    public String category;
    public String handlerKey;
    public Boolean active;
    public Boolean readOnly;
    public Boolean requiresApproval;
    public Boolean requiresProject;
    public Map<String, Object> parameters;
    public Boolean available() {
      return active && readOnly && !requiresApproval;
    }
  }
  public class Request {
    public String name;
    public Map<String, Object> arguments;
    public Request(String name, Map<String, Object> arguments) {
      this.name = name;
      this.arguments = arguments;
    }
  }
  // Supplied by trusted Apex, never deserialized from function arguments.
  public class Context {
    public Id agentId;
    public Id projectId;
    public Id requirementId;
    public Id runId;
    public Id stepRunId;
    public Context(Id agentId, Id projectId) {
      this.agentId = agentId;
      this.projectId = projectId;
    }
  }
  public class Result {
    public String toolName;
    public Boolean success = false;
    public Object output;
    public String errorCode;
    public String message;
    public Long durationMs;
    public Boolean truncated = false;
    public Boolean retryable = false;
    public Result fail(String code, String message) {
      success = false;
      output = null;
      errorCode = code;
      this.message = message;
      return this;
    }
  }
}
