import { LightningElement } from "lwc";
import builds from "@salesforce/apex/AIOfficeController.builds";
import watch from "@salesforce/apex/AIOfficeController.watch";
import { colorOf } from "c/aiAgentLook";
import { clock, floor, frame, live, story } from "./story";

// The room in its own units. Everything is placed in percent of it.
const ROOM = { width: 1200, height: 680, desks: 930 };
const DESK = { width: 260, height: 240 };
const GITHUB = { key: "github", name: "GitHub", x: 1070, y: 560, scale: 1 };
const TICK = 100;
const POLL = 4000; // A build that works
const LOOK = 15000; // Is there a new build?
const ACTIVE = ["In Progress", "Waiting for Approval"];
const SPEEDS = [
  { label: "Slow", value: "0.5" },
  { label: "Normal", value: "1" },
  { label: "Fast", value: "2" },
  { label: "Very fast", value: "4" }
];
const ENDS = {
  Completed: "Finished",
  Failed: "Stopped",
  Rejected: "Rejected",
  Cancelled: "Cancelled"
};
const STEPS = {
  approval: "Approval",
  publishChanges: "Branch",
  createPullRequest: "Pull request",
  runAutomatedTests: "Tests"
};
const percent = (value, whole) => `${(100 * value) / whole}%`;
const active = (build) => ACTIVE.includes(build?.status);
const calm = () =>
  window.matchMedia?.("(prefers-reduced-motion: reduce)")?.matches === true;

export default class AiOffice extends LightningElement {
  speeds = SPEEDS;
  speed = "1";
  list;
  data;
  error;
  tale = { scenes: [], length: 0 };
  at = 0;
  playing = false;
  // Difference between the clock of Salesforce and this browser.
  drift = 0;
  now = Date.now();
  ticker;
  poller;
  last;
  version = 0;
  followed;

  connectedCallback() {
    this.open();
  }
  disconnectedCallback() {
    this.version++;
    clearInterval(this.ticker);
    clearTimeout(this.poller);
  }

  // On a small screen the room is wider than the page. Follow the work.
  renderedCallback() {
    const place = this.data && this.view.place;
    if (!place || place === this.followed) return;
    this.followed = place;
    const box = this.template.querySelector(".scroll");
    const x = this.spot(place)?.x;
    if (!x || box.scrollWidth <= box.clientWidth) return;
    box.scrollTo({
      left: (x / ROOM.width) * box.scrollWidth - box.clientWidth / 2,
      behavior: calm() ? "auto" : "smooth"
    });
  }

  async open() {
    await this.refreshList();
    const first = this.list?.find(active) || this.list?.[0];
    if (first) await this.load(first.id);
    this.poll();
  }
  async refreshList() {
    try {
      this.list = await builds();
      this.error = null;
    } catch (e) {
      this.fail(e);
    }
  }
  fail(e) {
    this.error = e?.body?.message || "Unable to load the office.";
  }
  async load(id, keep) {
    const version = ++this.version;
    try {
      const data = await watch({ runId: id });
      if (version !== this.version) return;
      const wasLive = keep && this.isLive;
      this.data = data;
      this.drift = new Date(data.now).getTime() - Date.now();
      this.now = data.now ? new Date(data.now).getTime() : Date.now();
      this.tale = story(data);
      this.error = null;
      if (this.isLive) this.playing = false;
      // A build that just ended stays at its end. Another one starts to play.
      else if (wasLive) this.at = this.tale.length;
      else if (!keep) {
        this.at = 0;
        this.playing = !calm();
      }
      this.run();
    } catch (e) {
      if (version === this.version) this.fail(e);
    }
  }
  poll() {
    clearTimeout(this.poller);
    // eslint-disable-next-line @lwc/lwc/no-async-operation
    this.poller = setTimeout(
      async () => {
        if (!document.hidden) {
          if (this.isLive) await this.load(this.data.id, true);
          else await this.refreshList();
        }
        if (this.isConnected) this.poll();
      },
      this.isLive ? POLL : LOOK
    );
  }

  // One clock moves the replay, or counts the seconds of a live build.
  run() {
    clearInterval(this.ticker);
    this.last = Date.now();
    if (!this.playing && !this.isLive) return;
    // eslint-disable-next-line @lwc/lwc/no-async-operation
    this.ticker = setInterval(() => this.tick(), this.isLive ? 1000 : TICK);
  }
  tick() {
    const now = Date.now();
    if (this.isLive) {
      this.now = now + this.drift;
      return;
    }
    // A hidden tab stops its timers. The replay then continues where it was.
    const passed = Math.min(0.5, (now - this.last) / 1000);
    this.last = now;
    this.at = Math.min(this.tale.length, this.at + passed * Number(this.speed));
    if (this.at >= this.tale.length) {
      this.playing = false;
      this.run();
    }
  }

  get isLive() {
    return active(this.data);
  }
  get ready() {
    return this.data != null;
  }
  get empty() {
    return this.list && !this.list.length;
  }
  get loading() {
    return !this.error && !this.ready && !this.empty;
  }
  get view() {
    return this.isLive ? live(this.data, this.now) : frame(this.tale, this.at);
  }
  get finished() {
    return !this.isLive && this.view.over;
  }

  get buildOptions() {
    return (this.list || []).map((b) => ({
      value: b.id,
      label: `${active(b) ? "● " : ""}${b.run} · ${b.name}`
    }));
  }
  get buildId() {
    return this.data?.id;
  }
  get otherLive() {
    return this.isLive
      ? null
      : this.list?.find((b) => active(b) && b.id !== this.data?.id);
  }
  get badge() {
    if (this.isLive) return "Live";
    return "Replay";
  }
  get badgeCss() {
    return this.isLive ? "badge live" : "badge";
  }
  get playLabel() {
    if (this.finished) return "Play again";
    return this.playing ? "Pause" : "Play";
  }
  get roomCss() {
    // Only a pause stops the movement. After the end the office stays alive.
    return this.isLive || this.playing || this.finished ? "room" : "room still";
  }
  get wallClock() {
    return (this.finished && this.total) || clock(this.view.real);
  }
  get total() {
    const { started, completed } = this.data;
    return completed
      ? clock((new Date(completed) - new Date(started)) / 1000)
      : null;
  }
  get wallNote() {
    if (this.isLive) return "since the start";
    return this.total ? `of ${this.total}` : "";
  }

  get stations() {
    return floor(this.data.team, ROOM.desks, ROOM.height);
  }
  spot(key) {
    return [...this.stations, GITHUB].find((s) => s.key === key);
  }
  // What each place has finished until this moment.
  get finishedScenes() {
    const { scenes } = this.tale;
    if (this.isLive || this.view.over) return scenes;
    return scenes.slice(0, Math.max(0, this.view.index));
  }
  results(key) {
    const own = this.finishedScenes.filter((s) => s.place === key);
    return { own, latest: own[own.length - 1] };
  }
  get desks() {
    const { place, pose } = this.view;
    const still = this.roomCss.includes("still");
    return this.stations.map((s) => {
      const { own, latest } = this.results(s.key);
      const here = s.key === place && !this.finished;
      const width = DESK.width * s.scale;
      const height = DESK.height * s.scale;
      return {
        ...s,
        still,
        pose: here ? pose : "idle",
        mark: here || !latest ? "none" : this.markOf(latest),
        detail: this.detailOf(s.key, own, here),
        css: here ? "station on" : "station",
        style: `left:${percent(s.x - width / 2, ROOM.width)};top:${percent(
          s.y - height,
          ROOM.height
        )};width:${percent(width, ROOM.width)}`
      };
    });
  }
  markOf(scene) {
    return scene.status === "Completed" ? "done" : "failed";
  }
  detailOf(key, own, here) {
    if (!own.length) {
      if (here) return key === "approval" ? "Needs a person" : "Working";
      return key === "approval" ? "A person decides" : "Waiting for work";
    }
    if (key === "approval")
      return `${own.length} ${own.length === 1 ? "decision" : "decisions"}`;
    const tokens = own.reduce((sum, s) => sum + (s.tokens || 0), 0);
    const files = own.reduce((sum, s) => sum + s.files, 0);
    return [
      files && `${files} ${files === 1 ? "file" : "files"} read`,
      `${tokens.toLocaleString()} tokens`
    ]
      .filter(Boolean)
      .join(" · ");
  }

  // The server that stands for everything on GitHub.
  get server() {
    const { own, latest } = this.results("github");
    const busy = this.view.place === "github" && !this.finished;
    const done = (type) =>
      own.some((s) => s.type === type && s.status === "Completed");
    const unit = (type, label) => ({
      key: type,
      label,
      css: done(type) ? "unit ready" : "unit",
      sign: done(type) ? "✓" : "–"
    });
    return {
      css: `server${busy && this.view.pose === "busy" ? " busy" : ""}${
        latest && this.markOf(latest) === "failed" && !busy ? " broken" : ""
      }`,
      units: [
        unit("publishChanges", "Branch"),
        unit("createPullRequest", "Pull request"),
        unit("runAutomatedTests", "Tests")
      ]
    };
  }

  get folder() {
    const { place } = this.view;
    const s = place && this.spot(place);
    if (!s) return null;
    const github = s.key === "github";
    const x = github ? s.x - 118 : s.x - 92 * s.scale;
    const y = github ? s.y - 40 : s.y - 78 * s.scale;
    const pace = this.isLive ? 1 : 1 / Number(this.speed);
    return {
      style: `left:${percent(x, ROOM.width)};top:${percent(
        y,
        ROOM.height
      )};transition-duration:${pace.toFixed(2)}s`
    };
  }
  get bubble() {
    const { text, place, since, saved, pose } = this.view;
    const s = place && this.spot(place);
    if (!text || !s || this.finished) return null;
    const github = s.key === "github";
    const top = github ? s.y - 330 : s.y - 208 * s.scale;
    return {
      text,
      saved: saved ? `Last saved: ${saved}` : null,
      since: since == null ? null : `for ${clock(since)}`,
      css: `bubble ${pose}`,
      style: `left:${percent(s.x, ROOM.width)};bottom:${percent(
        ROOM.height - top,
        ROOM.height
      )}`
    };
  }
  get ending() {
    if (!this.finished) return null;
    const good = this.data.status === "Completed";
    const scenes = this.tale.scenes;
    const pull = scenes.some(
      (s) => s.type === "createPullRequest" && s.status === "Completed"
    );
    const stop = [...scenes].reverse().find((s) => s.status === "Failed");
    const last = stop?.beats[stop.beats.length - 1];
    return {
      good,
      css: good ? "ending good" : "ending",
      title: ENDS[this.data.status] || this.data.status,
      text: good
        ? pull
          ? "The pull request is ready."
          : "All steps are done."
        : last?.code
          ? `${this.spot(stop.place)?.name || "Agent"}: ${last.code}`
          : last?.text || "The build did not reach its end."
    };
  }
  get confetti() {
    if (!this.ending?.good || calm()) return [];
    return Array.from({ length: 28 }, (_, i) => ({
      key: i,
      style: `left:${(i * 37) % 100}%;background:${colorOf(
        this.data.team[i % Math.max(1, this.data.team.length)]?.key
      )};animation-delay:${((i * 13) % 20) / 10}s`
    }));
  }

  // The way of the build. Each part of the replay can be chosen.
  get route() {
    const names = new Map(this.data.team.map((a) => [a.key, a.name]));
    const now = this.isLive ? -1 : this.view.index;
    const parts = this.tale.scenes.map((s, index) => {
      const on = index === now && !this.finished;
      const past = this.isLive || this.finished || index < now;
      const failed = s.status !== "Completed";
      return {
        key: s.id,
        index,
        label: STEPS[s.type] || names.get(s.place) || "Agent",
        current: on ? "step" : null,
        css: `part${on ? " on" : ""}${past ? " past" : ""}${
          failed ? " failed" : ""
        }`,
        dot: `background:${s.type === "agent" ? colorOf(s.place) : "#475569"}`
      };
    });
    // A live build also shows the step that is not finished yet.
    const { id, place } = this.isLive ? this.view : {};
    if (id) {
      const { type } = this.data.steps.find((s) => s.id === id);
      parts.push({
        key: id,
        label: STEPS[type] || names.get(place) || "Agent",
        current: "step",
        css: "part on",
        dot: `background:${type === "agent" ? colorOf(place) : "#475569"}`
      });
    }
    return parts;
  }
  // For screen readers: who works now. Not every single action.
  get spoken() {
    if (this.ending) return `${this.ending.title}. ${this.ending.text}`;
    const s = this.view.place && this.spot(this.view.place);
    return s ? `${s.name} is working.` : "";
  }

  // The actions until now, newest first, as text.
  get log() {
    const { index, beat, over } = this.view;
    const names = new Map(
      [...this.stations, GITHUB].map((s) => [s.key, s.name])
    );
    const rows = [];
    this.tale.scenes.forEach((s, i) => {
      if (!this.isLive && !over && i > index) return;
      s.beats.forEach((b, j) => {
        if (!this.isLive && !over && i === index && j > beat) return;
        rows.push({
          key: `${s.id}-${j}`,
          who: names.get(s.place) || "Agent",
          text: b.text,
          dot: `background:${s.type === "agent" ? colorOf(s.place) : "#475569"}`
        });
      });
    });
    return rows.reverse().slice(0, 8);
  }
  get hasLog() {
    return this.log.length > 0;
  }

  choose(event) {
    return this.show(event.detail.value);
  }
  goLive() {
    return this.show(this.otherLive.id);
  }
  async show(id) {
    await this.load(id);
    this.poll();
  }
  setSpeed(event) {
    this.speed = event.detail.value;
  }
  toggle() {
    const again = this.finished;
    if (again) this.at = 0;
    this.playing = again || !this.playing;
    this.run();
  }
  jump(event) {
    if (this.isLive) return;
    const scene = this.tale.scenes[Number(event.currentTarget.dataset.index)];
    // A little after its start, so that the folder is already on its way.
    this.at = scene.from + 0.01;
    this.playing = true;
    this.run();
  }
}
