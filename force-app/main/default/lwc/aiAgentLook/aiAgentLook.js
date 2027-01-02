// The color of each agent, the same on every screen. A color belongs to an
// agent, never to its place in a list. The order is that of the workflow, and it
// keeps similar colors apart in a chart.
export const COLORS = {
  business_analyst: "#257de0",
  solution_architect: "#f47230",
  developer: "#00b894",
  qa_engineer: "#f2a600",
  code_reviewer: "#ee7fac"
};
export const OTHER_COLOR = "#8e8e8e";
const ORDER = Object.keys(COLORS);
export const colorOf = (key) => COLORS[key] || OTHER_COLOR;
export const placeOf = (key) => ORDER.indexOf(key) + 1 || 99;
