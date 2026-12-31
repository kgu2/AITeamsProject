const CONTEXT = 3;
const LIMIT = 2000;

function split(text) {
  if (text === null || text === undefined || text === "") return [];
  const lines = text.replace(/\r\n/g, "\n").split("\n");
  if (lines[lines.length - 1] === "") lines.pop();
  return lines;
}

// Every added and removed line is always returned. Only unchanged lines far
// from a change are folded.
export function diff(before, after) {
  const a = split(before);
  const b = split(after);
  const rows = [];
  if (a.length > LIMIT || b.length > LIMIT) {
    a.forEach((text) => rows.push({ sign: "-", text }));
    b.forEach((text) => rows.push({ sign: "+", text }));
  } else {
    const width = b.length + 1;
    const table = new Uint16Array((a.length + 1) * width);
    for (let i = a.length - 1; i >= 0; i--)
      for (let j = b.length - 1; j >= 0; j--)
        table[i * width + j] =
          a[i] === b[j]
            ? table[(i + 1) * width + j + 1] + 1
            : Math.max(table[(i + 1) * width + j], table[i * width + j + 1]);
    let i = 0;
    let j = 0;
    while (i < a.length || j < b.length) {
      if (i < a.length && j < b.length && a[i] === b[j]) {
        rows.push({ sign: " ", text: a[i++] });
        j++;
      } else if (
        i < a.length &&
        (j >= b.length ||
          table[(i + 1) * width + j] >= table[i * width + j + 1])
      )
        rows.push({ sign: "-", text: a[i++] });
      else rows.push({ sign: "+", text: b[j++] });
    }
  }
  const near = rows.map(() => false);
  rows.forEach((row, n) => {
    if (row.sign !== " ")
      for (
        let k = Math.max(0, n - CONTEXT);
        k <= Math.min(rows.length - 1, n + CONTEXT);
        k++
      )
        near[k] = true;
  });
  const result = [];
  let folded = 0;
  const fold = () => {
    if (folded)
      result.push({
        key: "f" + result.length,
        sign: "",
        text: `${folded} unchanged ${folded === 1 ? "line" : "lines"}`,
        css: "line folded"
      });
    folded = 0;
  };
  rows.forEach((row, n) => {
    if (!near[n]) {
      folded++;
      return;
    }
    fold();
    result.push({
      key: n,
      ...row,
      css:
        "line" +
        (row.sign === "+" ? " added" : row.sign === "-" ? " removed" : "")
    });
  });
  fold();
  return {
    rows: result,
    added: rows.filter((x) => x.sign === "+").length,
    removed: rows.filter((x) => x.sign === "-").length
  };
}
