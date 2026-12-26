import { createElement } from "lwc";
import AgentTester from "c/agentTester";
import preview from "@salesforce/apex/AgentTestingController.previewPrompt";
import execute from "@salesforce/apex/AgentTestingController.executeAgent";
jest.mock(
  "@salesforce/apex/AgentTestingController.previewPrompt",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AgentTestingController.executeAgent",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
const flush = () =>
  new Promise((resolve) => require("timers").setImmediate(resolve));
const context = {
  id: "a01",
  version: "v1",
  agent: {
    Name: "Example",
    Agent_Key__c: "example",
    Provider__c: "OpenAI",
    Is_Active__c: true
  },
  variables: []
};
let el, root;
const button = (label) =>
  [...root.querySelectorAll("lightning-button")].find((b) => b.label === label);
const fields = () => [...root.querySelectorAll("lightning-textarea")];
function answer(value, index = 0) {
  const input = fields()[index];
  input.value = value;
  input.dispatchEvent(new CustomEvent("change"));
}
beforeEach(() => {
  el = createElement("c-agent-tester", { is: AgentTester });
  el.context = context;
  document.body.appendChild(el);
  root = el.shadowRoot;
});
afterEach(() => {
  el.remove();
  jest.resetAllMocks();
});
it("previews literal named inputs and clears preview on edit", async () => {
  el.context = {
    ...context,
    agent: { ...context.agent, User_Prompt_Template__c: "{{a}} {{b}} {{a}}" },
    variables: ["a", "b"]
  };
  await flush();
  expect(fields().map((i) => i.label)).toEqual(["a", "b"]);
  const literal = '  $1\n{"name":"{{b}}"}  ';
  answer(literal);
  answer("text", 1);
  preview.mockResolvedValue({
    systemPrompt: "Instructions",
    userPrompt: "Resolved"
  });
  button("Preview Prompt").click();
  await flush();
  expect(preview).toHaveBeenCalledWith({
    agentId: "a01",
    variables: { a: literal, b: "text" },
    userPrompt: null
  });
  expect(root.textContent).toContain("Instructions");
  expect(root.textContent).toContain("Resolved");
  answer("new");
  await flush();
  expect(root.textContent).not.toContain("Resolved");
  expect(execute).not.toHaveBeenCalled();
});
it("executes direct input once and displays safe plain text and measured zeros", async () => {
  let finish;
  execute.mockReturnValue(
    new Promise((resolve) => {
      finish = resolve;
    })
  );
  answer("Direct");
  button("Execute Agent").click();
  button("Execute Agent").click();
  await flush();
  expect(execute).toHaveBeenCalledTimes(1);
  expect(execute).toHaveBeenCalledWith({
    agentId: "a01",
    userPrompt: "Direct",
    variables: {}
  });
  expect(root.querySelector("lightning-spinner")).toBeTruthy();
  expect(button("Preview Prompt").disabled).toBe(true);
  const outputText = "<b>Hello</b>\n world";
  finish({
    outputText,
    status: "completed",
    model: "actual",
    durationMs: 0,
    inputTokens: 0
  });
  await flush();
  expect(root.querySelector(".text").textContent).toBe(outputText);
  expect(root.querySelector("b")).toBeNull();
  expect(root.textContent).toContain("0 ms");
  expect(root.textContent).toContain("Unavailable");
  expect(root.textContent).toContain("actual");
  button("Reset Inputs").click();
  await flush();
  expect(fields()[0].value).toBe("");
  expect(root.querySelector(".text")).toBeNull();
});
it("allows a static template with no answers", async () => {
  el.context = {
    ...context,
    agent: { ...context.agent, User_Prompt_Template__c: "Static" }
  };
  await flush();
  expect(fields()).toHaveLength(0);
  execute.mockResolvedValue({ outputText: "done" });
  button("Execute Agent").click();
  await flush();
  expect(execute).toHaveBeenCalledWith({
    agentId: "a01",
    userPrompt: null,
    variables: {}
  });
});
it("rejects blank input and preserves answers on incomplete and unexpected errors", async () => {
  button("Execute Agent").click();
  await flush();
  expect(execute).not.toHaveBeenCalled();
  answer("Retry");
  execute.mockRejectedValueOnce({ body: { message: "Response incomplete." } });
  button("Execute Agent").click();
  await flush();
  expect(root.textContent).toContain("incomplete");
  expect(fields()[0].value).toBe("Retry");
  execute.mockRejectedValueOnce({
    body: { message: "secret", stackTrace: "trace" }
  });
  button("Execute Agent").click();
  await flush();
  expect(root.textContent).not.toContain("secret");
});
it("ignores late results after switching agents", async () => {
  let finish;
  execute.mockReturnValue(
    new Promise((resolve) => {
      finish = resolve;
    })
  );
  answer("Old");
  button("Execute Agent").click();
  el.context = { ...context, id: "a02" };
  finish({ outputText: "Stale" });
  await flush();
  expect(root.textContent).not.toContain("Stale");
  expect(fields()[0].value).toBe("");
});
it("copies the exact response and falls back when clipboard access fails", async () => {
  const writeText = jest
    .fn()
    .mockResolvedValueOnce(undefined)
    .mockRejectedValueOnce(new Error());
  Object.defineProperty(navigator, "clipboard", {
    value: { writeText },
    configurable: true
  });
  try {
    answer("Direct");
    execute.mockResolvedValue({ outputText: " line\n two " });
    button("Execute Agent").click();
    await flush();
    button("Copy Response").click();
    await flush();
    expect(writeText).toHaveBeenCalledWith(" line\n two ");
    expect(root.textContent).toContain("Response copied");
    button("Copy Response").click();
    await flush();
    expect(root.textContent).toContain("Clipboard unavailable");
  } finally {
    delete navigator.clipboard;
  }
});
