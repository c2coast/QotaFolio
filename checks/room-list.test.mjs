// The mod's Room takes Claude Code's own list of agents as the one source of who exists and in what state. Before each
// post hub.ts hands it the list as a `roster` event, and the Room's rows are the main loop and every agent in the list
// taken last. It keeps notes, by agent id, of what only the stream says: each agent's phase, its tool's caption and
// its lines. Each expected value here is worked out by hand from the events a test gives.
import assert from "node:assert/strict";
import { test } from "node:test";
import { Room } from "../plugin/mod/room.ts";

/** An entry of the list as the mod reads it (statement.ts, `Listed`). */
const listed = (id, more = {}) => ({
  id, kind: "subagent", parent: "main", name: null, description: `agent ${id}`, type: "general-purpose", status: "running",
  model: "claude-opus-5-5", effort: "medium", tokens: null, window: null, startedAt: 1_000, lastAt: null, ...more,
});
const roster = (t, ...agents) => ({ t, ev: "roster", agents });
const spawn = (t, agent, parent = "main", brief = "Go.") =>
  ({ t, ev: "spawn", agent, parent, kind: "subagent", name: null, description: `agent ${agent}`, type: "general-purpose", brief });
const NONE = new Set();
const rows = (room, want = NONE) => Object.fromEntries(room.statements(want).map((s) => [s.id, s]));
const ids = (room) => room.statements(NONE).map((s) => s.id);

test("a post names who the list taken last names: an agent heard of waits for a list that names it, and leaves with the first that does not", () => {
  const room = new Room(0);
  room.take(spawn(10, "a1"));
  assert.deepEqual(ids(room), ["main"]);
  room.take(roster(20, listed("a1")));
  assert.deepEqual(ids(room), ["main", "a1"]);
  room.take(roster(30));
  assert.deepEqual(ids(room), ["main"]);
});

// The post asked for the list at 15, and a1 was launched at 20, while the list was on its way: that list cannot name it.
test("an agent launched while Claude Code's list was being read keeps its notes, for the next list to name it", () => {
  const room = new Room(0);
  room.take(spawn(20, "a1", "main", "Read the plan."));
  room.take(roster(15));
  assert.deepEqual(ids(room), ["main"]);
  room.take(roster(30, listed("a1")));
  assert.deepEqual(rows(room).a1.lines, [{ t: 20, kind: "message", from: "main", text: "Read the plan." }]);
});

test("each word Claude Code says of an agent's state, as a row says it, and a word it may say later as at work", () => {
  const words = ["pending", "running", "waiting", "idle", "completed", "failed", "killed", "paused"];
  const room = new Room(0);
  room.take(roster(10, ...words.map((status) => listed(status, { status }))));
  assert.deepEqual(words.map((w) => rows(room)[w].status), ["running", "running", "waiting", "idle", "finished", "failed", "stopped", "running"]);
});

test("an ended row says when it ended: the end the mod heard, else the agent's last request, else its start", () => {
  const room = new Room(0);
  room.take(spawn(10, "a1"));
  room.take({ t: 50, ev: "report", agent: "a1", status: "finished", text: "Done." });
  room.take(roster(60,
    listed("a1", { status: "completed", startedAt: 10, lastAt: 40 }),
    listed("a2", { status: "completed", startedAt: 5, lastAt: 40 }),
    listed("a3", { status: "failed", startedAt: 5 }),
    listed("a4", { lastAt: 40 })));
  const r = rows(room);
  assert.deepEqual(["a1", "a2", "a3", "a4"].map((id) => [r[id].endedAt, r[id].doing?.phase ?? null, r[id].doing?.since ?? null]), [
    [50, "ended", 50],
    [40, "ended", 40],
    [5, "ended", 5],
    [null, null, null], // at work, and the mod has heard nothing of it
  ]);
});

test("an agent resumed at any time is posted at work again, also after the list forgot it and its notes were let go", () => {
  const room = new Room(0);
  room.take(spawn(10, "a1", "main", "Answer the first question."));
  room.take({ t: 11, ev: "step", agent: "a1", model: "claude-opus-5-5", effort: "medium" });
  room.take({ t: 20, ev: "report", agent: "a1", status: "finished", text: "The first answer. More." });
  room.take(roster(21, listed("a1", { status: "completed", startedAt: 10, lastAt: 11 })));
  assert.deepEqual([rows(room).a1.status, rows(room).a1.endedAt, rows(room).a1.text], ["finished", 20, 1]);
  // About 35 seconds after its end Claude Code's list no longer holds it. The post after that list says its end once
  // more, and the next list lets its notes go.
  room.take(roster(56));
  assert.deepEqual(ids(room), ["main", "a1"]);
  room.take({ t: 56, ev: "answered", agents: ["main", "a1"] });
  room.take(roster(57));
  assert.deepEqual(ids(room), ["main"]);
  room.take({ t: 62, ev: "resume", agent: "a1", text: "Now the second question." });
  room.take(roster(63, listed("a1", { startedAt: 62, lastAt: 11 })));
  const a1 = rows(room, new Set(["a1", "main"])).a1;
  assert.deepEqual([a1.status, a1.doing.phase, a1.doing.since, a1.endedAt, a1.text], ["running", "calling", 62, null, 1]);
  assert.deepEqual(a1.lines, [{ t: 62, kind: "message", from: "main", text: "Now the second question." }]);
  assert.deepEqual(rows(room, new Set(["main"])).main.lines.map((l) => `${l.kind} ${l.agent} ${l.text}`), ["launched a1 agent a1", "ended a1 The first answer."]);
});

test("a fresh copy among agents at work posts each from the list, and an event for an agent it has no notes for starts them", () => {
  // As after Claude Code loaded the plugin again: a1 waits on its own agent a2.
  const room = new Room(1_000);
  room.take(roster(1_001, listed("a1", { status: "waiting" }), listed("a2", { parent: "a1" })));
  const before = rows(room, new Set(["a1", "a2"]));
  assert.deepEqual(["a1", "a2"].map((id) => [before[id].status, before[id].parent, before[id].doing, before[id].text, before[id].lines]), [
    ["waiting", "main", null, 0, []],
    ["running", "a1", null, 0, []],
  ]);
  room.take({ t: 1_010, ev: "chunk", agent: "a2", chunk: { kind: "thinking", index: 0, text: "Which file first?" } });
  assert.deepEqual(rows(room).a2.doing, { phase: "thinking", since: 1_010, tool: null, writing: null });
  // Its end goes into its parent's lines, as the list names the parent.
  room.take({ t: 1_020, ev: "report", agent: "a2", status: "finished", text: "The parser. It drops the last field." });
  const after = rows(room, new Set(["a1"]));
  assert.deepEqual([after.a1.text, after.a1.lines], [1, [{ t: 1_020, kind: "ended", agent: "a2", status: "finished", text: "The parser." }]]);
});

test("an agent the list lets go is named, ended and with its lines, until a post that names it is answered", () => {
  // A headless session's list lets a foreground agent go just after its end, never saying it ended. a2's end was not
  // heard, so it leaves at once.
  const room = new Room(0);
  room.take(spawn(10, "a1"));
  room.take(spawn(10, "a2"));
  room.take(roster(11, listed("a1"), listed("a2")));
  room.statements(NONE); // the post of that list carries both briefs
  room.take({ t: 20, ev: "report", agent: "a1", status: "finished", text: "Done." });
  room.take(roster(21));
  const a1 = rows(room).a1;
  assert.deepEqual([ids(room), a1.status, a1.endedAt, a1.doing.phase, a1.text], [["main", "a1"], "finished", 20, "ended", 1]);
  // That post failed: the next list names it no more, and the next post names it again, its lines with it.
  room.take(roster(22));
  assert.deepEqual(rows(room).a1.lines, [{ t: 10, kind: "message", from: "main", text: "Go." }]);
  room.take({ t: 23, ev: "answered", agents: ["main", "a1"] });
  room.take(roster(24));
  assert.deepEqual(ids(room), ["main"]);
});

test("an end the mod heard is said while the list still says the agent runs, until it works again", () => {
  // Inside the agent.report hook Claude Code's list says running, and a headless session's list lets a foreground agent
  // go just after, never saying it ended. Its end is said in the post of the report, so the app keeps it as ended.
  const room = new Room(0);
  room.take(spawn(10, "a1"));
  room.take({ t: 20, ev: "report", agent: "a1", status: "stopped", text: "" });
  room.take(roster(21, listed("a1", { lastAt: 15 })));
  assert.deepEqual([rows(room).a1.status, rows(room).a1.endedAt, rows(room).a1.doing.phase], ["stopped", 20, "ended"]);
  assert.equal(room.atWork, true, "the list says it runs, so the next post goes in a second");
  room.take({ t: 30, ev: "resume", agent: "a1", text: "Go on." });
  room.take(roster(31, listed("a1", { lastAt: 15 })));
  assert.deepEqual([rows(room).a1.status, rows(room).a1.endedAt, rows(room).a1.doing.phase], ["running", null, "calling"]);
});

test("a row carries its lines in the post that first says their change, and again whenever the app wants them", () => {
  const room = new Room(0);
  room.take(roster(1, listed("a1")));
  room.take(spawn(2, "a1"));
  const carried = (want = NONE) => room.statements(want).map((s) => `${s.id} ${s.text}${s.lines ? ` ${s.lines.map((l) => l.text).join("|")}` : ""}`);
  assert.deepEqual(carried(), ["main 1 agent a1", "a1 1 Go."]);
  assert.deepEqual(carried(), ["main 1", "a1 1"], "nothing changed since");
  assert.deepEqual(carried(new Set(["a1"])), ["main 1", "a1 1 Go."], "the app lacks them, as after a post that failed");
  room.take({ t: 3, ev: "step", agent: "a1", model: "claude-opus-5-5", effort: "medium" });
  room.take({ t: 4, ev: "chunk", agent: "a1", chunk: { kind: "text", index: 0, text: "Done here." } });
  room.take({ t: 5, ev: "complete", agent: "a1" });
  assert.deepEqual(carried(), ["main 1", "a1 2 Go.|Done here."]);
});

test("a row's text counts each change to its lines", () => {
  const room = new Room(0);
  room.take(roster(1, listed("a1")));
  room.take(spawn(2, "a1"));
  room.take({ t: 3, ev: "step", agent: "a1", model: "claude-opus-5-5", effort: "medium" });
  room.take({ t: 4, ev: "chunk", agent: "a1", chunk: { kind: "tool", index: 0, id: "toolu_1", name: "Bash" } });
  room.take({ t: 5, ev: "chunk", agent: "a1", chunk: { kind: "input", index: 0, json: '{"command": "ls", "description": "List the files"}' } });
  room.take({ t: 6, ev: "chunk", agent: "a1", chunk: { kind: "stop", usage: null } });
  assert.deepEqual(room.take({ t: 9, ev: "step", agent: "a1", model: "claude-opus-5-5", effort: "medium" }), ["toolu_1"]);
  room.take({ t: 10, ev: "results", agent: "a1", results: [{ id: "toolu_1", text: "a\nb", isError: false }] });
  const [main, a1] = room.statements(NONE);
  // The brief, the ran line, and its result folded into it: three changes to two lines. The main loop's launch line.
  assert.deepEqual([main.text, a1.text, a1.lines.map((l) => l.text)], [1, 3, ["Go.", "List the files"]]);
  assert.deepEqual([a1.lines[1].result, a1.lines[1].ms], ["exit 0 · 2 lines", 3]);
});

test("the main loop's row is its own: the dials of its last step, its last request's context over its window, and the stream's status", () => {
  // Claude Code 2.1.334 listed tokenCount 8338 for an agent whose request read 100 + 8168 cached + 50 written to the
  // cache, and wrote 20: the same count the mod makes for the main loop, which is in no list.
  const room = new Room(5);
  room.take({ t: 0, ev: "window", agent: "main", window: 200000 });
  room.take({ t: 1, ev: "step", agent: "main", model: "claude-opus-5-5", effort: "high" });
  room.take({ t: 2, ev: "chunk", agent: "main", chunk: { kind: "stop", usage: { input_tokens: 100, output_tokens: 20, cache_read_input_tokens: 8168, cache_creation_input_tokens: 50 } } });
  const main = () => rows(room).main;
  assert.deepEqual([main().model, main().effort, main().context, main().status, main().startedAt], ["claude-opus-5-5", "high", { tokens: 8338, window: 200000 }, "running", 5]);
  room.take({ t: 3, ev: "complete", agent: "main" });
  assert.deepEqual([main().status, main().doing.phase], ["idle", "idle"]);
});

test("a teammate in a pane of its own puts no Room at work: its own process posts its work", () => {
  // Claude Code says a pane is running by what it last wrote in its team's roster, and a pane that closed or died
  // leaves that word standing.
  const room = new Room(0);
  room.take(roster(1, listed("mate@team", { kind: "pane", name: "mate" })));
  assert.equal(room.atWork, false);
  room.take(roster(2, listed("mate@team", { kind: "pane", name: "mate" }), listed("helper@team", { kind: "teammate", name: "helper" })));
  assert.equal(room.atWork, true, "an in-process teammate's loop runs here");
});

test("the Room is at work while an agent of the list runs, waits or is pending, and not while each rests or has ended", () => {
  const room = new Room(0);
  for (const [status, atWork] of [["running", true], ["waiting", true], ["pending", true], ["idle", false], ["completed", false], ["killed", false]]) {
    room.take(roster(1, listed("a1", { status }), listed("a2", { status: "failed" })));
    assert.equal(room.atWork, atWork, status);
  }
  room.take(roster(2));
  assert.equal(room.atWork, false);
});

test("a teammate's word that it is idle puts it at rest by its name in the list, and one message is one line", () => {
  const room = new Room(0);
  room.take(roster(1, listed("mate@team", { kind: "pane", name: "mate", status: "running" })));
  room.take({ t: 1, ev: "spawn", agent: "mate@team", parent: "main", kind: "pane", name: "mate", description: "team leaf", type: null, brief: "Do it." });
  const idle = JSON.stringify({ type: "idle_notification", from: "mate", result: "All done. More." });
  // Claude Code 2.1.334 hands the lead the same message twice: to session.receive, then in its turn's envelope.
  room.take({ t: 2, ev: "receive", agent: "main", from: "mate", text: idle });
  room.take({ t: 2, ev: "receive", agent: "main", from: "mate", text: idle });
  room.take({ t: 3, ev: "compacting", agent: "main" });
  room.take({ t: 4, ev: "compacted", agent: "main", before: 900, after: 100, skipped: false });
  const r = rows(room, new Set(["main"]));
  assert.deepEqual(r["mate@team"].doing.phase, "idle");
  assert.deepEqual(r.main.lines.map((l) => [l.kind, l.text, l.from ?? l.after]), [
    ["launched", "team leaf", undefined],
    ["message", "All done.", "mate"],
    ["compacted", "context compacted", 100],
  ]);
});
