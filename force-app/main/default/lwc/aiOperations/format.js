// Numbers, dates and the geometry of the chart.
export const number = (value) =>
  Math.round(value || 0).toLocaleString(undefined);
export function percent(used, allowed) {
  return allowed > 0 ? Math.floor((100 * (used || 0)) / allowed) : 0;
}
export const compact = (value) => {
  if (value < 10000) return number(value);
  return value < 1000000
    ? `${+(value / 1000).toFixed(1)}K`
    : `${+(value / 1000000).toFixed(2)}M`;
};
export function duration(seconds) {
  if (seconds == null) return "–";
  return seconds < 60
    ? `${Math.round(seconds)} s`
    : `${(seconds / 60).toFixed(1)} min`;
}
// Codes are fixed words. Anything else is not shown.
export function clean(code) {
  return /^[A-Za-z0-9_ .-]{1,80}$/.test(code || "") ? code : "Other";
}

// "2027-01-02" is a calendar day. It must not move with the time zone.
function dateOf(value) {
  const day = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value || "");
  return day ? new Date(+day[1], day[2] - 1, +day[3]) : new Date(value);
}
export function shortDay(value) {
  if (!value) return "–";
  return dateOf(value).toLocaleDateString(undefined, {
    month: "short",
    day: "numeric"
  });
}

// The smallest round step that covers the highest value with four steps.
export function scale(highest) {
  if (!(highest > 0)) return 1;
  const size = 10 ** Math.floor(Math.log10(highest / 4));
  const step = [1, 2, 2.5, 5, 10].find((n) => n * size * 4 >= highest);
  return step * size;
}

export function chart(days, series, selected) {
  const named = new Set(series.map((s) => s.id));
  const rows = days.map(({ day, agents }) => {
    const values = series.map((s) => ({
      id: s.id,
      name: s.name,
      swatch: s.swatch,
      value:
        s.id === "other"
          ? Object.entries(agents)
              .filter(([id]) => !named.has(id))
              .reduce((sum, [, n]) => sum + n, 0)
          : agents[s.id] || 0
    }));
    return {
      day,
      label: shortDay(day),
      values,
      total: values.reduce((sum, v) => sum + v.value, 0)
    };
  });
  const step = scale(Math.max(0, ...rows.map((r) => r.total)));
  const top = step * 4;
  const every = Math.ceil(rows.length / 7);
  const columns = rows.map((r, index) => ({
    day: r.day,
    index,
    css: index === selected ? "slot on" : "slot",
    // Counted from the end, so that today always has its label.
    tick: (rows.length - 1 - index) % every === 0 ? r.label : null,
    stack: `height:${(100 * r.total) / top}%`,
    parts: r.values
      .filter((v) => v.value > 0)
      .map((v) => ({
        id: v.id,
        style: `flex-grow:${v.value};${v.swatch}`
      }))
  }));
  const text = (r) => ({
    day: r.day,
    label: r.label,
    total: number(r.total),
    values: r.values.map((v) => ({ ...v, text: number(v.value) }))
  });
  const shown = rows[selected];
  const place = ((selected + 0.5) / rows.length) * 100;
  return {
    columns,
    lines: [4, 3, 2, 1, 0].map((n) => ({
      n,
      label: compact(n * step),
      style: `bottom:${n * 25}%`
    })),
    tip: shown && {
      ...text(shown),
      values: text(shown).values.filter((v) => v.value > 0),
      style: place > 50 ? `right:${100 - place + 2}%` : `left:${place + 2}%`
    },
    // Newest first, and only days with usage.
    table: rows
      .filter((r) => r.total > 0)
      .reverse()
      .map(text)
  };
}
