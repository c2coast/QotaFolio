// The Room mod turns a stream of events into each agent's statement. Two files in recordings/room/three-levels/
// hold one stand-in session: events.jsonl, what Claude Code handed the mod, and posts.jsonl, what the mod posted,
// which Kit's RoomContractTests reads too. Each post's line says after how many events the mod made it, and
// whether the post before it failed, so that the replay of the events gives the posts body for body.
// When the mod's posts change on purpose, run the stand-in session again (tools/standin room), write its
// events and posts over the two files, and run `QF_RECORD_CUTS=1 node --test checks/room.test.mjs`, which
// finds each post's cut again and writes it into posts.jsonl.
// Every other expected value is worked out by hand from the stand-in's script (tools/standin-model.py),
// never read off the mod.
import assert from "node:assert/strict";
import { readFileSync, writeFileSync } from "node:fs";
import { test } from "node:test";
import { Room, KEEP_ENDED } from "../plugin/mod/room.ts";
import { CaptionScanner, clip, firstSentence, fold, said } from "../plugin/mod/lines.ts";

const events = readFileSync(new URL("../recordings/room/three-levels/events.jsonl", import.meta.url), "utf8")
  .trim()
  .split("\n")
  .map((l) => JSON.parse(l));

/** Replays events into a Room, as the app would hear them: each post's statements merged into what it
 * holds, a statement without lines keeping the lines it had. `at` sees the view after each event. */
function replay(stream, at = () => {}) {
  const room = new Room(stream[0].t);
  const view = new Map();
  for (const e of stream) {
    room.take(e);
    for (const s of room.statements(e.t).statements) view.set(s.id, { ...s, lines: s.lines ?? view.get(s.id)?.lines });
    at(e, view);
  }
  return { room, view };
}

const postsUrl = new URL("../recordings/room/three-levels/posts.jsonl", import.meta.url);
const posts = readFileSync(postsUrl, "utf8").trim().split("\n").map((l) => JSON.parse(l));

/** The Room as the mod had it when it made post `n` of `cuts`: it was born when the main loop started, took
 * the events up to the cut, and had the post before it failed first, which marks its agents changed again. */
function postAt(cuts, n) {
  const room = new Room(posts[0].body.agents[0].startedAt);
  let taken = 0;
  let failed = null;
  let agents;
  for (let i = 0; i <= n; i++) {
    while (taken < cuts[i].events) room.take(events[taken++]);
    if (cuts[i].retried) failed?.();
    ({ statements: agents, failed } = room.statements(posts[i].at));
  }
  return agents;
}

if (process.env.QF_RECORD_CUTS) {
  // Finds, for each post in turn, the first cut that gives its body, and writes the cuts into posts.jsonl.
  const cuts = [];
  for (let n = 0; n < posts.length; n++) {
    let found = null;
    for (let upto = cuts.at(-1)?.events ?? 0; upto <= events.length && !found; upto++) {
      for (const retried of [false, true]) {
        cuts[n] = { events: upto, retried };
        try {
          assert.deepEqual(JSON.parse(JSON.stringify(postAt(cuts, n))), posts[n].body.agents);
          found = cuts[n];
          break;
        } catch {}
      }
    }
    assert.ok(found, `no cut of the events gives post ${n + 1}`);
  }
  writeFileSync(postsUrl, posts.map((p, n) => JSON.stringify({ ...p, cut: cuts[n] })).join("\n") + "\n");
}

test("replaying the events through the mod's Room gives each recorded post, body for body", () => {
  const cuts = posts.map((p) => p.cut);
  assert.ok(cuts.every((c) => Number.isInteger(c?.events)), "posts.jsonl has no cut: see the head of this file");
  for (let n = 0; n < posts.length; n++) {
    assert.deepEqual(JSON.parse(JSON.stringify(postAt(cuts, n))), posts[n].body.agents, `post ${n + 1}`);
  }
});

const { view } = replay(events);
const by = (description) => [...view.values()].find((a) => a.description === description);
const texts = (a) => a.lines.map((l) => `${l.kind}${l.from ? ` from ${l.from}` : ""}: ${l.text}`);

test("every agent of the session is in the Room: the main loop, three levels of a chain, and three at once", () => {
  assert.equal(view.size, 7);
  const [one, two, three] = ["chain level one", "chain level two", "chain level three"].map(by);
  assert.deepEqual([one.parent, two.parent, three.parent], ["main", one.id, two.id]);
  for (const d of ["fan quick leaf", "fan slow sleeper", "fan failing one"]) assert.equal(by(d).parent, "main");
});

test("each agent's model and effort are what was sent: asked for, or its parent's", () => {
  const dials = Object.fromEntries([...view.values()].map((a) => [a.description ?? a.id, `${a.model} ${a.effort}`]));
  assert.deepEqual(dials, {
    main: "claude-opus-5-5 medium",
    "chain level one": "claude-opus-5-5 medium", // asked nothing: the main loop's
    "chain level two": "claude-sonnet-5-5 low", // asked sonnet and low
    "chain level three": "claude-haiku-5-5 low", // asked haiku: its parent's low
    "fan quick leaf": "claude-haiku-5-5 high",
    "fan slow sleeper": "claude-sonnet-5-5 medium",
    "fan failing one": "claude-opus-5-5 medium",
  });
});

test("at its end each agent holds its answer, or why it failed", () => {
  const ends = Object.fromEntries([...view.values()].map((a) => [a.description ?? a.id, [a.status, a.answer ?? a.failure]]));
  assert.deepEqual(ends, {
    main: ["idle", "ROOM-FINAL main is done."],
    "chain level one": ["finished", "LEVEL-1-FINAL child said: "],
    "chain level two": ["finished", "LEVEL-2-FINAL child said: "],
    "chain level three": ["finished", "LEAF-FINAL-ANSWER the leaf finished its tool call."],
    "fan quick leaf": ["finished", "LEAF-FINAL-ANSWER the leaf finished its tool call."],
    "fan slow sleeper": ["finished", "SLOW-FINAL slept."],
    "fan failing one": ["failed", "API Error: 400 QF stand-in refuses this request on purpose"],
  });
  for (const a of view.values()) assert.equal(a.endedAt !== null, ["finished", "failed", "stopped"].includes(a.status), a.id);
});

test("an agent's answer goes with its next step, and an agent that ended keeps it", () => {
  // The script ends with the main loop's turn: it answers "ROOM-FINAL main is done." and waits, its answer in
  // its statement. In an interactive session the person asks again, which is a turn and a step of the main
  // loop. That step closes the turn the answer ended, so the next statement carries none and the loop runs.
  // The six agents that ended take no step, so each keeps the answer it ended with.
  const t = events.at(-1).t;
  const again = [
    ...events,
    { t: t + 1000, ev: "turn", agent: "main", text: "QF-ROOM again" },
    { t: t + 1100, ev: "step", agent: "main", model: "claude-opus-5-5", effort: "medium" },
  ];
  const before = replay(events).view.get("main");
  assert.deepEqual([before.status, before.answer], ["idle", "ROOM-FINAL main is done."]);
  const { room, view: after } = replay(again);
  assert.deepEqual([after.get("main").status, after.get("main").answer], ["running", null]);
  for (const d of ["chain level one", "chain level two", "chain level three", "fan quick leaf", "fan slow sleeper"]) {
    assert.equal(by(d).answer, [...after.values()].find((a) => a.description === d).answer, d);
  }
  // A step posts the agent whole, so what is sent while the loop streams holds no answer.
  room.take({ t: t + 1200, ev: "chunk", agent: "main", chunk: { kind: "text", index: 0, text: "Working." } });
  assert.equal(room.statements(t + 1300).statements.find((s) => s.id === "main").answer, null);
});

test("the main loop's lines: what it was asked, what it said, each launch and each end", () => {
  assert.deepEqual(texts(view.get("main")), [
    "message from user: QF-ROOM",
    "said: Main launches a chain three levels deep.",
    "launched: chain level one",
    "ended: LEVEL-1-FINAL child said:",
    "said: Main launches three at once.",
    "launched: fan quick leaf",
    "launched: fan slow sleeper",
    "launched: fan failing one",
    "ended: API Error: 400 QF stand-in refuses this request on purpose",
    "ended: SLOW-FINAL slept.",
    "ended: LEAF-FINAL-ANSWER the leaf finished its tool call.",
    "said: ROOM-FINAL main is done.",
  ]);
  const ended = view.get("main").lines.filter((l) => l.kind === "ended");
  assert.deepEqual(ended.map((l) => [l.agent, l.status]), [
    [by("chain level one").id, "finished"],
    [by("fan failing one").id, "failed"],
    [by("fan slow sleeper").id, "finished"],
    [by("fan quick leaf").id, "finished"],
  ]);
});

test("a leaf's lines: its brief, its prose, its tool folded to a count with its time, and its answer", () => {
  const leaf = by("fan quick leaf");
  assert.deepEqual(texts(leaf), [
    "message from main: QF-LEAF",
    "said: Leaf line 0. Leaf line 1. Leaf line 2. Leaf line 3. Leaf line 4. Leaf line 5. Leaf line 6. Leaf line 7.",
    "ran: leaf echo after a second",
    "said: LEAF-FINAL-ANSWER the leaf finished its tool call.",
  ]);
  const ran = leaf.lines[2];
  assert.deepEqual({ tool: ran.tool, result: ran.result, ok: ran.ok }, { tool: "Bash", result: "exit 0 · 1 line", ok: true });
  assert.ok(ran.ms >= 1000 && ran.ms < 2500, `sleep 1 took ${ran.ms} ms`);
  const slept = by("fan slow sleeper").lines.find((l) => l.kind === "ran");
  assert.deepEqual([slept.text, slept.result], ["slow sleep 3 seconds", "exit 0 · 0 lines"]);
  assert.ok(slept.ms >= 3000 && slept.ms < 4500, `sleep 3 took ${slept.ms} ms`);
  assert.equal(texts(by("chain level three"))[0], `message from ${by("chain level two").id}: QF-DEPTH 0`);
});

test("each agent is in the Room with its parent and model from the event that launched it", () => {
  const seen = new Map();
  replay(events, (e, v) => {
    if (e.ev === "spawn") seen.set(e.agent, { ...v.get(e.agent) });
  });
  assert.equal(seen.size, 6);
  for (const a of seen.values()) {
    assert.ok(a.parent && a.model?.startsWith("claude-"), `${a.description}: ${a.parent} ${a.model}`);
    assert.equal(a.status, "running");
  }
});

test("what an agent is doing, as it works: thinking, writing, its call typed then run, its parents waiting", () => {
  const id = events.find((e) => e.ev === "spawn" && e.description === "chain level three").agent;
  const phases = [];
  let writing, running, parents;
  replay(events, (e, v) => {
    const a = v.get(id);
    if (!a || e.agent !== id) return;
    const d = a.doing;
    const label = d.phase + (d.tool ? `:${d.tool.name}` : "");
    if (phases.at(-1) !== label) phases.push(label);
    if (d.phase === "writing" && !phases.includes("composing:Bash")) writing = d.writing;
    if (d.phase === "tool" && !running) {
      running = d.tool;
      const two = v.get(a.parent);
      parents = [two.doing.phase, v.get(two.parent).doing.phase];
    }
  });
  assert.deepEqual(phases, ["calling", "thinking", "writing", "composing:Bash", "tool:Bash", "calling", "writing", "idle", "ended"]);
  assert.match(writing.head, /^Leaf line 0\. Leaf line 1\./);
  assert.match(writing.tail, /Leaf line 7\. $/);
  assert.deepEqual(running, { name: "Bash", caption: "leaf echo after a second", others: 0 });
  assert.deepEqual(parents, ["waiting", "waiting"]);
});

test("context is the last request's whole input and its output, over the model's window", () => {
  const last = new Map();
  for (const e of events) if (e.ev === "chunk" && e.chunk.kind === "stop") last.set(e.agent, e.chunk.usage);
  for (const [id, u] of last) {
    const tokens = u.input_tokens + u.cache_read_input_tokens + u.cache_creation_input_tokens + u.output_tokens;
    assert.deepEqual(view.get(id).context, { tokens, window: 1000000 }, id);
  }
  // Claude Code 2.1.334 listed tokenCount 8338 for an agent whose request read 100 + 8168 cached + 50
  // written to the cache, and wrote 20.
  const room = new Room(0);
  room.take({ t: 0, ev: "window", agent: "main", window: 200000 });
  room.take({ t: 1, ev: "step", agent: "main", model: "claude-opus-5-5", effort: "high" });
  room.take({ t: 2, ev: "chunk", agent: "main", chunk: { kind: "stop", usage: { input_tokens: 100, output_tokens: 20, cache_read_input_tokens: 8168, cache_creation_input_tokens: 50 } } });
  assert.deepEqual(room.statements(3).statements[0].context, { tokens: 8338, window: 200000 });
});

test("a post carries only the agents that changed, and lines only when they changed", () => {
  const room = new Room(0);
  room.take({ t: 1, ev: "spawn", agent: "a1", parent: "main", kind: "subagent", name: null, description: "one", type: null, model: "m", call: null, brief: "Go." });
  const first = room.statements(2).statements;
  assert.deepEqual(first.map((s) => [s.id, s.lines?.length]), [["main", 1], ["a1", 1]]);
  room.take({ t: 3, ev: "step", agent: "a1", model: "m", effort: "low" });
  const second = room.statements(4);
  assert.deepEqual(second.statements.map((s) => [s.id, "lines" in s]), [["a1", false]]);
  second.failed();
  assert.deepEqual(room.statements(5).statements.map((s) => s.id), ["a1"]);
  assert.equal(room.changed, false);
  room.all();
  assert.deepEqual(room.statements(6).statements.map((s) => [s.id, s.lines.length]), [["main", 1], ["a1", 1]]);
  room.take({ t: 7, ev: "report", agent: "a1", status: "finished", text: "Done." });
  room.statements(8);
  assert.equal(room.statements(7 + KEEP_ENDED).statements.length, 0);
  room.all();
  assert.deepEqual(room.statements(8 + KEEP_ENDED).statements.map((s) => s.id), ["main"], "an agent ended ten minutes ago leaves");
});

test("a teammate's word that it is idle carries its answer, one message is one line, and a compaction is a line", () => {
  const room = new Room(0);
  room.take({ t: 1, ev: "spawn", agent: "mate@team", parent: "main", kind: "pane", name: "mate", description: "team leaf", type: null, model: "claude-haiku-5-5", call: null, brief: "Do it." });
  room.take({ t: 2, ev: "receive", agent: "main", from: "mate", text: JSON.stringify({ type: "idle_notification", from: "mate", result: "All done. More." }) });
  // Claude Code 2.1.334 hands the lead the same message twice: to session.receive, then in its turn's envelope.
  room.take({ t: 2, ev: "receive", agent: "main", from: "mate", text: JSON.stringify({ type: "idle_notification", from: "mate", result: "All done. More." }) });
  room.take({ t: 3, ev: "compacting", agent: "main" });
  room.take({ t: 4, ev: "compacted", agent: "main", before: 900, after: 100, skipped: false });
  const s = Object.fromEntries(room.statements(5).statements.map((x) => [x.id, x]));
  assert.deepEqual([s["mate@team"].status, s["mate@team"].answer, s["mate@team"].doing.phase], ["idle", "All done. More.", "idle"]);
  assert.deepEqual(s.main.lines.map((l) => [l.kind, l.text, l.from ?? l.after]), [
    ["launched", "team leaf", undefined],
    ["message", "All done.", "mate"],
    ["compacted", "context compacted", 100],
  ]);
});

test("a result is folded from what the transcript keeps of it, never kept itself", () => {
  // The texts Claude Code 2.1.334 kept for a Bash call that printed three lines, one that printed nothing,
  // one that ended with exit 3, and a Read of a file of four lines.
  assert.deepEqual(fold("Bash", "a\nb\nc", false), { result: "exit 0 · 3 lines", ok: true });
  assert.deepEqual(fold("Bash", "(Bash completed with no output)", false), { result: "exit 0 · 0 lines", ok: true });
  assert.deepEqual(fold("Bash", "Exit code 3", true), { result: "exit 3", ok: false });
  assert.deepEqual(fold("Read", "1\tone\n2\ttwo\n3\tthree\n4\tfour\n5\t", false), { result: "4 lines", ok: true });
  assert.deepEqual(fold("Grep", "Found 2 files\na.ts\nb.ts", false), { result: "2 files", ok: true });
  assert.deepEqual(fold("Edit", "The file was updated.", false), { result: "done", ok: true });
});

test("a said line is the block's first 400 characters, cut at its last sentence end", () => {
  // Ten sentences of 50 characters: the first 400 hold eight whole ones, the last ending at character 399.
  const sentence = `${"A".repeat(48)}. `;
  assert.equal(said(sentence.repeat(10)), sentence.repeat(8).trimEnd());
  assert.equal(said("No sentence end at all ".repeat(30)).length, 400);
  assert.equal(said("**Found it.** The `parse()` call drops `n`."), "Found it. The parse() call drops n.");
});

test("a call's caption is read while it is typed, a path from the session's folder", () => {
  const scan = new CaptionScanner("Read");
  scan.feed('{"file_path": "/work/proj/src/a');
  assert.equal(scan.caption("/work/proj", "/home/x"), "src/a");
  scan.feed('.ts", "limit": 5}');
  assert.equal(scan.caption("/work/proj", "/home/x"), "src/a.ts");
});

test("an answer over 20 000 characters is cut there, never inside a character, and ends with a sentence that says so", () => {
  const room = new Room(0);
  for (const agent of ["a1", "a2"]) {
    room.take({ t: 1, ev: "spawn", agent, parent: "main", kind: "subagent", name: null, description: agent, type: null, model: "m", call: null, brief: "Go." });
  }
  room.take({ t: 2, ev: "report", agent: "a1", status: "finished", text: "Word. ".repeat(5000) });
  room.take({ t: 2, ev: "report", agent: "a2", status: "finished", text: `${"x".repeat(19_999)}😀 and more` });
  const answers = Object.fromEntries(room.statements(3).statements.map((s) => [s.id, s.answer]));
  const same = (actual, expected) => assert.ok(actual === expected, `the answer ends …${actual.slice(-120)}, ${actual.length} characters`);
  same(answers.a1, `${"Word. ".repeat(3333)}Wo\n\n[The Room keeps the first 20000 characters of an answer, and this one has 30000.]`);
  same(answers.a2, `${"x".repeat(19_999)}\n\n[The Room keeps the first 20000 characters of an answer, and this one has 20010.]`);
});

// A string is made of 16-bit units, and an emoji is a pair of them. A cut inside a pair leaves half an emoji,
// which JSON.stringify writes as an escape and the app's decoder refuses, so the whole post is lost.
const strings = (value) =>
  typeof value === "string" ? [value] : value && typeof value === "object" ? Object.values(value).flatMap(strings) : [];
const wellFormed = (value) => strings(value).every((s) => s === s.toWellFormed());

test("a text with an emoji across each cut gives statements whose every string is well formed", () => {
  const room = new Room(0);
  const e = "🤖";
  // One block of 560 units whose emoji spans unit 159-160, the end of the first 160 and, 400 from the end, the start of the last 400.
  room.take({ t: 1, ev: "chunk", agent: "main", chunk: { kind: "text", index: 0, text: `${"x".repeat(159)}${e}${"y".repeat(399)}` } });
  let main = room.statements(2).statements.find((s) => s.id === "main");
  assert.ok(wellFormed(main), "the block in progress is cut inside an emoji");
  assert.equal(main.doing.writing.head, "x".repeat(159));
  assert.equal(main.doing.writing.tail, "y".repeat(399));
  // The shown head holds 320 units, and the said head 1200: both end inside an emoji.
  room.take({ t: 3, ev: "chunk", agent: "main", chunk: { kind: "text", index: 1, text: `${"x".repeat(319)}${e}z` } });
  main = room.statements(4).statements.find((s) => s.id === "main");
  assert.ok(wellFormed(main), "the shown head is cut inside an emoji");
  room.take({ t: 5, ev: "chunk", agent: "main", chunk: { kind: "text", index: 2, text: `${"x".repeat(1199)}${e}z` } });
  room.take({ t: 6, ev: "chunk", agent: "main", chunk: { kind: "text", index: 3, text: "next" } });
  // A launch's caption is cut to 160, a failure to 400, an answer's first sentence to 240.
  room.take({ t: 7, ev: "spawn", agent: "a1", parent: "main", kind: "subagent", name: null, description: `${"x".repeat(158)}${e}z`, type: null, model: "m", call: null, brief: "Go." });
  room.take({ t: 8, ev: "failure", agent: "a1", text: `${"x".repeat(398)}${e}z` });
  room.take({ t: 9, ev: "report", agent: "a1", status: "finished", text: `${"x".repeat(238)}${e}z` });
  const sent = room.statements(10).statements;
  assert.ok(wellFormed(sent), "a line or a field is cut inside an emoji");
  assert.ok(sent.some((s) => s.lines?.some((l) => l.kind === "said")), "the said lines are in the statements");
});

test("said, clip and the first sentence keep an emoji whole at each cut", () => {
  const e = "🤖";
  assert.equal(said(`${"x".repeat(398)}${e}${"z".repeat(50)}`), `${"x".repeat(398)}…`);
  assert.equal(said(`${"x".repeat(1999)}${e}`), `${"x".repeat(399)}…`);
  assert.equal(firstSentence(`${"x".repeat(238)}${e} more`), `${"x".repeat(238)}…`);
  assert.equal(clip(`${e}${"x".repeat(5)}`, 2), "…");
  assert.equal(clip(`ab${e}`, 4), `ab${e}`);
});
