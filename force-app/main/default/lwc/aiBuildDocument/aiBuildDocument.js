import { LightningElement, api } from "lwc";
import { parse } from "./markdown";
import { diff } from "./diff";

const OPERATIONS = { CREATE: "New", UPDATE: "Changed", DELETE: "Removed" };

function json(value) {
  if (!value || value.trimStart()[0] !== "{") return null;
  try {
    return JSON.parse(value);
  } catch {
    return null;
  }
}

export default class AiBuildDocument extends LightningElement {
  text;
  blocks = [];
  proposal;
  files = [];
  empty = false;

  @api get body() {
    return this.text;
  }
  set body(value) {
    this.text = value;
    const data = json(value);
    this.proposal = data?.proposal || (data?.files && data) || null;
    this.files = (this.proposal?.files || []).map((f) => {
      const original = data.evidence?.originals?.[f.path];
      // Without the original, show the new file and say so.
      const known = f.operation === "CREATE" || original !== undefined;
      const change = diff(known ? original : "", f.content);
      return {
        key: f.path,
        path: f.path,
        name: f.path.split("/").pop(),
        operation: OPERATIONS[f.operation] || f.operation,
        rows: change.rows,
        note: known
          ? `${change.added} added, ${change.removed} removed`
          : "Original not available. The full new file is shown."
      };
    });
    this.blocks = this.proposal
      ? parse(this.proposal.summary)
      : data
        ? parse(
            data.summary ||
              "This result is available in the technical details of this build."
          )
        : parse(value);
    this.empty = !this.proposal && !this.blocks.length;
  }
}
