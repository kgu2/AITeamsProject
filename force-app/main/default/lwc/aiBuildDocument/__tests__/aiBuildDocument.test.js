import { createElement } from "lwc";
import Component from "c/aiBuildDocument";
import { parse } from "../markdown";
import { diff } from "../diff";

function show(body) {
  const el = createElement("c-ai-build-document", { is: Component });
  el.body = body;
  document.body.appendChild(el);
  return el.shadowRoot;
}
afterEach(() => {
  while (document.body.firstChild)
    document.body.removeChild(document.body.firstChild);
});

it("shows Markdown as headings, lists, tables and code", () => {
  const root = show(
    "# Goal\n\nShow **the owner** in `card`.\n\n- One\n2. Two\n\n| A | B |\n| - | - |\n| 1 | 2 |\n\n```\nx = 1\n```"
  );
  expect(root.querySelector("h4").textContent).toBe("Goal");
  expect(root.querySelector("strong").textContent).toBe("the owner");
  expect(root.querySelector("code").textContent).toBe("card");
  expect(root.querySelectorAll("li")).toHaveLength(2);
  expect(root.querySelectorAll("td")).toHaveLength(2);
  expect(root.querySelector("pre").textContent).toBe("x = 1");
});
it("never turns agent text into HTML", () => {
  const root = show("<img src=x onerror=alert(1)> [here](javascript:alert(1))");
  expect(root.querySelector("img")).toBeNull();
  expect(root.querySelector("a")).toBeNull();
  expect(root.textContent).toContain("<img src=x");
});
it("shows every changed line and folds distant unchanged lines", () => {
  const before = Array.from({ length: 30 }, (_, i) => "line " + i).join("\n");
  const after = before.replace("line 15", "changed").replace("line 29", "end");
  const change = diff(before, after);
  expect([change.added, change.removed]).toEqual([2, 2]);
  const text = change.rows.map((r) => r.sign + r.text);
  expect(text).toContain("-line 15");
  expect(text).toContain("+changed");
  expect(text).toContain("-line 29");
  expect(text).toContain("+end");
  expect(text[0]).toBe("12 unchanged lines");
});
it("shows large files in full instead of comparing them", () => {
  const change = diff("a\n".repeat(2100), "b");
  expect([change.added, change.removed]).toEqual([1, 2100]);
});
it("shows new, changed and removed files", () => {
  const root = show(
    JSON.stringify({
      proposal: {
        summary: "Adds a greeting",
        files: [
          { path: "lwc/a/a.js", operation: "UPDATE", content: "two" },
          { path: "lwc/b/b.js", operation: "CREATE", content: "new" },
          { path: "lwc/c/c.js", operation: "DELETE", content: null }
        ]
      },
      evidence: { originals: { "lwc/a/a.js": "one", "lwc/c/c.js": "gone" } }
    })
  );
  const files = [...root.querySelectorAll("section")];
  expect(files.map((f) => f.querySelector(".operation").textContent)).toEqual([
    "Changed",
    "New",
    "Removed"
  ]);
  expect(files[0].querySelectorAll(".added, .removed")).toHaveLength(2);
  expect(files[2].querySelector(".removed").textContent).toContain("gone");
  expect(root.textContent).toContain("Adds a greeting");
});
it("says when the original file or the document is not available", () => {
  const root = show(
    JSON.stringify({
      files: [{ path: "a.js", operation: "UPDATE", content: "x" }]
    })
  );
  expect(root.textContent).toContain("Original not available");
  expect(show("").textContent).toContain("cannot be shown here");
  expect(parse("")).toEqual([]);
});
