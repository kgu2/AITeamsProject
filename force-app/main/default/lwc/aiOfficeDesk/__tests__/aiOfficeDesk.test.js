import { createElement } from "lwc";
import Component from "c/aiOfficeDesk";
import { colorOf } from "c/aiAgentLook";

const show = (props) => {
  const element = createElement("c-ai-office-desk", { is: Component });
  Object.assign(element, { name: "Somebody", detail: "Working", ...props });
  document.body.appendChild(element);
  return element.shadowRoot;
};
afterEach(() => document.body.replaceChildren());

it("shows the name, the pose and the color of an agent", () => {
  const root = show({ agentKey: "developer", pose: "read" });
  expect(root.querySelector(".name").textContent).toBe("Somebody");
  expect(root.querySelector(".detail").textContent).toBe("Working");
  expect(root.querySelector("svg").getAttribute("class")).toBe("desk read");
  expect(root.querySelector(".body path").getAttribute("fill")).toBe(
    colorOf("developer")
  );
  expect(root.querySelector(".headphones")).not.toBeNull();
  expect(root.querySelector(".laptop")).not.toBeNull();
  expect(root.querySelector(".mark")).toBeNull();
});
it("gives the approval desk a stamp", () => {
  const root = show({ agentKey: "approval", mark: "done", still: true });
  expect(root.querySelector(".press")).not.toBeNull();
  expect(root.querySelector(".laptop")).toBeNull();
  expect(root.querySelector(".mark.good")).not.toBeNull();
  expect(root.querySelector("svg").getAttribute("class")).toContain("still");
});
it("draws agents that it does not know", () => {
  for (const agentKey of ["abc", "abcd", "abcde", undefined])
    expect(
      show({ agentKey, mark: "failed" }).querySelector(".mark.bad")
    ).not.toBeNull();
});
