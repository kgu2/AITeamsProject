// Finds advice against approval in a review that an agent wrote.
const AGAINST =
  /REQUEST[_ ]CHANGES|HUMAN_REQUIRED|\bdo not (?:approve|deploy|merge|publish|release)\b|(?:^|:\s*)reject(?:ed)?\b/i;
const VERDICT = /recommendation|decision|verdict/i;
const HEADING = /^(#{1,6})\s+(.*)$/;
const plain = (text) => text.replace(/\*\*|`/g, "").trim();

export function objection(source) {
  let under = false;
  let first = true;
  for (const line of (source || "").split(/\r?\n/)) {
    const text = plain(line);
    const heading = HEADING.exec(text);
    if (heading) under = VERDICT.test(heading[2]);
    // A review can also start with the required marker, without a heading.
    if (
      text &&
      (under || first || VERDICT.test(text)) &&
      AGAINST.test(heading ? heading[2] : text)
    )
      return (heading ? heading[2] : text).slice(0, 600);
    if (text) first = false;
  }
  return null;
}

// The findings section, or the start of the review when there is none.
export function findings(source, limit) {
  const lines = (source || "").split(/\r?\n/);
  const start = lines.findIndex((l) => /findings/i.test(HEADING.exec(l)?.[2]));
  if (start < 0) return (source || "").trim().slice(0, limit);
  const depth = HEADING.exec(lines[start])[1].length;
  let end = lines.findIndex(
    (l, i) => i > start && HEADING.exec(l)?.[1].length <= depth
  );
  if (end < 0) end = lines.length;
  return lines
    .slice(start + 1, end)
    .join("\n")
    .trim()
    .slice(0, limit);
}
