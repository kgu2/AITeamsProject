// Finds the list under an "Open questions" heading in an agent document.
export function openQuestions(source) {
  const found = [];
  let inside = false;
  for (const line of (source || "").split(/\r?\n/)) {
    const text = line.trim();
    if (/^#{1,6}\s/.test(text)) inside = /open questions/i.test(text);
    else if (inside) {
      const item = /^(?:[-*+]|\d+[.)])\s+(.*)$/.exec(text);
      if (item && !/^none\b/i.test(item[1]))
        found.push({
          key: found.length,
          text: item[1].replace(/\*\*|`/g, "")
        });
    }
  }
  return found;
}
