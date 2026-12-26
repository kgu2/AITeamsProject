import { createElement } from "lwc";
import AiPlayground from "c/aiPlayground";
import executePrompt from "@salesforce/apex/AIPlaygroundController.executePrompt";

jest.mock(
  "@salesforce/apex/AIPlaygroundController.executePrompt",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
const response = {
  outputText: "  A\n<b>text</b>",
  status: "completed",
  model: "snapshot",
  inputTokens: 0,
  outputTokens: 3,
  totalTokens: 3,
  durationMs: 50
};
const flush = async () => {
  await Promise.resolve();
  await Promise.resolve();
};
let root;
const find = (selector) => root.querySelector(selector);
const button = (label) =>
  Array.from(root.querySelectorAll("lightning-button")).find(
    (b) => b.label === label
  );
const field = (name) =>
  Array.from(
    root.querySelectorAll(
      "lightning-input, lightning-textarea, lightning-combobox"
    )
  ).find((f) => f.name === name);
function change(name, value) {
  const input = field(name);
  input.value = value;
  input.dispatchEvent(new CustomEvent("change", { detail: { value } }));
}
function run() {
  button("Run Prompt").click();
}

beforeEach(() => {
  const component = createElement("c-ai-playground", { is: AiPlayground });
  document.body.appendChild(component);
  root = component.shadowRoot;
  root.querySelectorAll("lightning-input, lightning-textarea").forEach((el) => {
    el.reportValidity = jest.fn();
    el.checkValidity = jest.fn(() => true);
  });
  Object.defineProperty(navigator, "clipboard", {
    configurable: true,
    value: { writeText: jest.fn() }
  });
});
afterEach(() => {
  document.body.removeChild(document.body.firstChild);
  delete navigator.clipboard;
  executePrompt.mockReset();
});

it("uses controller defaults, preserves plain text and shows measured zeros", async () => {
  executePrompt.mockResolvedValue(response);
  change("userPrompt", "Hello");
  run();
  await flush();
  expect(executePrompt).toHaveBeenCalledWith({
    userPrompt: "Hello",
    systemPrompt: null,
    model: "gpt-6-luna",
    maxOutputTokens: 2000,
    temperature: null,
    topP: null
  });
  expect(find(".text").textContent).toBe(response.outputText);
  expect(find(".text b")).toBeNull();
  expect(find("lightning-badge").label).toBe("completed");
  expect(find(".summary").textContent).toContain("snapshot");
  expect(
    Array.from(root.querySelectorAll("dd"), (el) => el.textContent)
  ).toEqual(["0", "3", "3", "50 ms"]);
});

it("blocks duplicate requests and disables conflicting actions until completion", async () => {
  let finish;
  executePrompt.mockReturnValue(
    new Promise((resolve) => {
      finish = resolve;
    })
  );
  change("userPrompt", "Hello");
  run();
  run();
  await flush();
  expect(executePrompt).toHaveBeenCalledTimes(1);
  expect(find("lightning-spinner")).not.toBeNull();
  ["Run Prompt", "Reset", "Copy Response"].forEach((label) =>
    expect(button(label).disabled).toBe(true)
  );
  expect(field("userPrompt").disabled).toBe(true);
  finish({ outputText: "Done" });
  await flush();
  expect(find("lightning-spinner")).toBeNull();
  expect(button("Run Prompt").disabled).toBe(false);
  expect(
    Array.from(root.querySelectorAll("dd"), (el) => el.textContent)
  ).toEqual(Array(4).fill("Unavailable"));
});

it("rejects whitespace and invalid numeric inputs locally", () => {
  change("userPrompt", "   ");
  run();
  expect(field("userPrompt").reportValidity).toHaveBeenCalled();
  change("userPrompt", "Valid");
  field("maxOutputTokens").checkValidity.mockReturnValue(false);
  run();
  expect(executePrompt).not.toHaveBeenCalled();
});

it("clears stale output, preserves prompts on failure and clears errors on retry", async () => {
  executePrompt
    .mockResolvedValueOnce(response)
    .mockRejectedValueOnce({ body: { message: "Increase maxOutputTokens." } })
    .mockResolvedValueOnce(response);
  change("userPrompt", "Hello");
  change("systemPrompt", "Brief");
  run();
  await flush();
  run();
  await flush();
  expect(find(".text")).toBeNull();
  expect(find('[role="alert"]').textContent).toContain("Increase");
  expect(field("userPrompt").value).toBe("Hello");
  expect(field("systemPrompt").value).toBe("Brief");
  expect(button("Copy Response").disabled).toBe(true);
  run();
  await flush();
  expect(find('[role="alert"]')).toBeNull();
  expect(find(".text")).not.toBeNull();
});

it("does not expose unexpected exception details", async () => {
  executePrompt.mockRejectedValue({
    body: { message: "private", stackTrace: "internal" }
  });
  change("userPrompt", "Hello");
  run();
  await flush();
  expect(find('[role="alert"]').textContent).toContain("administrator");
  expect(root.textContent).not.toContain("private");
});

it("enables sampling only on the supported model and resets all settings", async () => {
  executePrompt.mockResolvedValue(response);
  expect(field("temperature")).toBeUndefined();
  change("model", "gpt-4.1-mini");
  await flush();
  field("temperature").checkValidity = jest.fn(() => true);
  change("temperature", "0");
  change("userPrompt", "Hello");
  change("systemPrompt", "Brief");
  change("maxOutputTokens", "800");
  run();
  await flush();
  expect(executePrompt).toHaveBeenCalledWith({
    model: "gpt-4.1-mini",
    temperature: 0,
    topP: null,
    userPrompt: "Hello",
    systemPrompt: "Brief",
    maxOutputTokens: 800
  });
  button("Reset").click();
  await flush();
  expect(field("temperature")).toBeUndefined();
  expect(field("model").value).toBe("gpt-6-luna");
  expect(field("userPrompt").value).toBe("");
  expect(field("systemPrompt").value).toBe("");
  expect(Number(field("maxOutputTokens").value)).toBe(2000);
  expect(find(".text")).toBeNull();
  expect(find("lightning-badge").label).toBe("Ready");
});

it("copies exact output and offers manual copy on denial", async () => {
  executePrompt.mockResolvedValue(response);
  change("userPrompt", "Hello");
  run();
  await flush();
  button("Copy Response").click();
  await flush();
  expect(navigator.clipboard.writeText).toHaveBeenCalledWith(
    response.outputText
  );
  expect(root.textContent).toContain("Response copied");
  navigator.clipboard.writeText.mockRejectedValueOnce(new Error("denied"));
  button("Copy Response").click();
  await flush();
  expect(root.textContent).toContain("manually");
});
