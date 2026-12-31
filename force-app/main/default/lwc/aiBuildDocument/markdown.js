// Turns agent Markdown into plain data for the template. No HTML is created.
export function inline(text) {
  const parts = [];
  const pattern = /\*\*(.+?)\*\*|`([^`]+)`|\[([^\]]+)\]\([^)\s]*\)/g;
  let last = 0;
  let match;
  const add = (value, kind) =>
    value &&
    parts.push({
      key: parts.length,
      text: value,
      bold: kind === "bold",
      code: kind === "code",
      plain: !kind
    });
  while ((match = pattern.exec(text))) {
    add(text.slice(last, match.index));
    if (match[1]) add(match[1].replace(/`/g, ""), "bold");
    else if (match[2]) add(match[2], "code");
    else add(match[3]);
    last = pattern.lastIndex;
  }
  add(text.slice(last));
  return parts;
}

const cells = (line) =>
  line
    .trim()
    .replace(/^\||\|$/g, "")
    .split("|")
    .map((x, key) => ({ key, parts: inline(x.trim()) }));

export function parse(source) {
  const lines = (source || "").replace(/\r/g, "").split("\n");
  const blocks = [];
  let paragraph = [];
  const push = (block) => blocks.push({ key: blocks.length, ...block });
  const flush = () => {
    if (paragraph.length)
      push({ text: true, parts: inline(paragraph.join(" ")) });
    paragraph = [];
  };
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trimEnd();
    const trimmed = line.trim();
    const heading = /^#{1,6}\s+(.*)$/.exec(trimmed);
    const item = /^(?:[-*+]|(\d+)[.)])\s+(.*)$/.exec(trimmed);
    if (trimmed.startsWith("```")) {
      flush();
      const code = [];
      while (++i < lines.length && !lines[i].trim().startsWith("```"))
        code.push(lines[i]);
      push({ code: true, value: code.join("\n") });
    } else if (heading) {
      flush();
      push({ heading: true, parts: inline(heading[1]) });
    } else if (
      trimmed.startsWith("|") &&
      /^\|?[\s:|-]+$/.test((lines[i + 1] || "x").trim())
    ) {
      flush();
      const head = cells(trimmed);
      const rows = [];
      i++;
      while ((lines[i + 1] || "").trim().startsWith("|"))
        rows.push({ key: rows.length, cells: cells(lines[++i]) });
      push({ table: true, head, rows });
    } else if (item) {
      flush();
      const previous = blocks[blocks.length - 1];
      const entry = {
        marker: item[1] ? item[1] + "." : "•",
        style: `padding-left: ${/^\s{2,}/.test(line) ? 1.5 : 0}rem`,
        parts: inline(item[2])
      };
      if (previous?.list)
        previous.items.push({ key: previous.items.length, ...entry });
      else push({ list: true, items: [{ key: 0, ...entry }] });
    } else if (!trimmed || /^([-*_])\1{2,}$/.test(trimmed)) flush();
    else paragraph.push(trimmed);
  }
  flush();
  return blocks;
}
