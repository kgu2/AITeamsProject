import { LightningElement, api } from "lwc";
import { colorOf } from "c/aiAgentLook";

// How each person looks. Agents without an entry take one of the last looks.
const LOOKS = {
  business_analyst: { skin: "#f1c7a3", hair: "#5b3a29", style: "bun" },
  solution_architect: {
    skin: "#8d5a3b",
    hair: "#22191a",
    style: "short",
    prop: "plans"
  },
  developer: {
    skin: "#f6d3b8",
    hair: "#c8692e",
    style: "messy",
    prop: "headphones"
  },
  qa_engineer: {
    skin: "#c98f65",
    hair: "#2b2320",
    style: "long",
    prop: "checklist"
  },
  code_reviewer: {
    skin: "#ecbd97",
    hair: "#8b8f98",
    style: "short",
    prop: "glasses"
  },
  approval: { skin: "#d9a67c", hair: "#3a2a22", style: "short", prop: "stamp" }
};
const SPARE = [
  { skin: "#a9714b", hair: "#1f1a1a", style: "bun" },
  { skin: "#f3cdb0", hair: "#d8b25c", style: "long" },
  { skin: "#6f4630", hair: "#15110f", style: "messy" }
];
const APPROVAL = "#475569";

export default class AiOfficeDesk extends LightningElement {
  @api agentKey;
  @api name;
  @api detail;
  // idle, think, write, read, search, stuck, wait, stamp, done, failed
  @api pose = "idle";
  // none, done or failed: what the person finished with.
  @api mark = "none";
  @api still = false;

  get look() {
    const key = this.agentKey || "";
    return LOOKS[key] || SPARE[key.length % SPARE.length];
  }
  get css() {
    return `desk ${this.pose}${this.still ? " still" : ""}`;
  }
  get shirt() {
    return this.agentKey === "approval" ? APPROVAL : colorOf(this.agentKey);
  }
  get skin() {
    return this.look.skin;
  }
  get hair() {
    return this.look.hair;
  }
  // People do not blink and breathe together.
  get offset() {
    const key = this.agentKey || "";
    const delay = (key.charCodeAt(0) + key.length * 7) % 40;
    return `animation-delay:-${delay / 10}s`;
  }
  get isBun() {
    return this.look.style === "bun";
  }
  get isLong() {
    return this.look.style === "long";
  }
  get isMessy() {
    return this.look.style === "messy";
  }
  get hasHeadphones() {
    return this.look.prop === "headphones";
  }
  get hasGlasses() {
    return this.look.prop === "glasses";
  }
  get hasPlans() {
    return this.look.prop === "plans";
  }
  get hasChecklist() {
    return this.look.prop === "checklist";
  }
  get hasStamp() {
    return this.look.prop === "stamp";
  }
  get hasLaptop() {
    return !this.hasStamp;
  }
  get isDone() {
    return this.mark === "done";
  }
  get isFailed() {
    return this.mark === "failed";
  }
}
