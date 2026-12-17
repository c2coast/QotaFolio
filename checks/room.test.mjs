// The Room mod turns a stream of events into the rows of each post. Two files in recordings/room/three-levels/ hold one
// stand-in session, `tools/standin room`: events.jsonl, what the mod took, Claude Code's list before each post among it,
// and posts.jsonl, what the mod posted and what the app answered, which Kit's RoomContractTests reads too. The replay of
// the events gives the posts body for body (checks/room-replay.mjs says how). When the mod's posts change on purpose,
// make the recording again, as the head of tools/standin says.
// Every other expected value is worked out by hand from the stand-in's script (tools/standin-model.py), never read off
// the mod.
import assert from "node:assert/strict";
import { test } from "node:test";
import { Room } from "../plugin/mod/room.ts";
import { holdsPosts, load, replay } from "./room-replay.mjs";
import { CaptionScanner, clip, firstSentence, fold, said } from "../plugin/mod/lines.ts";

const rec = load("three-levels");
const { events } = rec;

test("replaying the events through the mod's Room gives each recorded post, body for body", () => holdsPosts(rec));

const { view } = replay(events);
const by = (description) => [...view.values()].find((a) => a.description === description);
const texts = (a) => a.lines.map((l) => `${l.kind}${l.from ? ` from ${l.from}` : ""}: ${l.text}`);

test("every agent of the session is in the Room: the main loop, three levels of a chain, and three at once", () => {
  assert.equal(view.size, 7);
  const [one, two, three] = ["chain level one", "chain level two", "chain level three"].map(by);
  assert.deepEqual([one.parent, two.parent, three.parent], ["main", one.id, two.id]);
  for (const d of ["fan quick leaf", "fan slow sleeper", "fan failing one"]) assert.equal(by(d).parent, "main");
});

test("each agent's model and effort are what its last request carried: asked for, or its parent's", () => {
  const dials = Object.fromEntries([...view.values()].map((a) => [a.description ?? a.id, `${a.model} ${a.effort}`]));
  assert.deepEqual(dials, {
    main: "claude-opus-5-5 medium",
    "chain level one": "claude-opus-5-5 medium", // asked nothing: the main loop's
    "chain level two": "claude-sonnet-5-5 low", // asked sonnet and low
    "chain level three": "claude-haiku-5-5 low", // asked haiku: its parent's low
    "fan quick leaf": "claude-haiku-5-5 high",
    "fan slow sleeper": "claude-sonnet-5-5 medium",
    // Its one request was refused, so Claude Code keeps no last request of it, and it was set no effort.
    "fan failing one": "claude-opus-5-5 null",
  });
});

test("at its end each agent has ended as the script says: finished, or failed with why", () => {
  const ends = Object.fromEntries([...view.values()].map((a) => [a.description ?? a.id, [a.status, a.failure]]));
  assert.deepEqual(ends, {
    main: ["idle", null],
    "chain level one": ["finished", null],
    "chain level two": ["finished", null],
    "chain level three": ["finished", null],
    "fan quick leaf": ["finished", null],
    "fan slow sleeper": ["finished", null],
    "fan failing one": ["failed", "API Error: 400 QF stand-in refuses this request on purpose"],
  });
  for (const a of view.values()) assert.equal(a.endedAt !== null, a.status !== "idle", a.id);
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

test("the posts carry each change of the main loop's lines as it happens, so the app holds all twelve, the last its final answer", () => {
  const carried = rec.posts.flatMap((p) => p.body.agents.filter((a) => a.id === "main" && a.lines));
  assert.deepEqual([carried.at(-1).text, carried.at(-1).lines.length, carried.at(-1).lines.at(-1).text], [12, 12, "ROOM-FINAL main is done."]);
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
  // The times are the recording's, read from events.jsonl, so these bounds read no clock of this run.
  assert.ok(ran.ms >= 1000 && ran.ms < 2500, `sleep 1 took ${ran.ms} ms`);
  const slept = by("fan slow sleeper").lines.find((l) => l.kind === "ran");
  assert.deepEqual([slept.text, slept.result], ["slow sleep 3 seconds", "exit 0 · 0 lines"]);
  assert.ok(slept.ms >= 3000 && slept.ms < 4500, `sleep 3 took ${slept.ms} ms`);
  assert.equal(texts(by("chain level three"))[0], `message from ${by("chain level two").id}: QF-DEPTH 0`);
});

test("each agent is posted from the first list that names it, at work under its parent", () => {
  const seen = new Map();
  replay(events, (e, v) => {
    if (e.ev !== "roster") return;
    for (const l of e.agents) if (!seen.has(l.id)) seen.set(l.id, { ...v.get(l.id) });
  });
  assert.equal(seen.size, 6);
  for (const a of seen.values()) {
    assert.ok(a.parent && a.model?.startsWith("claude-"), `${a.description}: ${a.parent} ${a.model}`);
    // The stand-in refuses the failing one's first request, so the first list may say it failed already.
    const atWork = a.description === "fan failing one" ? ["running", "failed"] : ["running", "waiting"];
    assert.ok(atWork.includes(a.status), `${a.description}: ${a.status}`);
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
  // It is posted from the first list that names it: calling, as its launch left it, unless it was thinking by then.
  assert.deepEqual(phases.slice(phases.indexOf("thinking")), ["thinking", "writing", "composing:Bash", "tool:Bash", "calling", "writing", "idle", "ended"]);
  assert.ok(phases.slice(0, phases.indexOf("thinking")).every((p) => p === "calling"), phases.join());
  assert.match(writing.head, /^Leaf line 0\. Leaf line 1\./);
  assert.match(writing.tail, /Leaf line 7\. $/);
  assert.deepEqual(running, { name: "Bash", caption: "leaf echo after a second", others: 0 });
  assert.deepEqual(parents, ["waiting", "waiting"]);
});

test("an agent's context is what Claude Code's list said of it last, and the main loop's is its last request's whole input and output", () => {
  const listed = new Map();
  for (const e of events) if (e.ev === "roster") for (const l of e.agents) listed.set(l.id, l);
  for (const [id, l] of listed) {
    // The failing one's only request was refused, so no request measured its context.
    const measured = view.get(id).description !== "fan failing one";
    assert.deepEqual(view.get(id).context, measured ? { tokens: l.tokens, window: l.window } : null, id);
  }
  const usage = events.filter((e) => e.agent === "main" && e.ev === "chunk" && e.chunk.kind === "stop").at(-1).chunk.usage;
  const tokens = usage.input_tokens + usage.cache_read_input_tokens + usage.cache_creation_input_tokens + usage.output_tokens;
  assert.deepEqual(view.get("main").context, { tokens, window: 1000000 });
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

// A string is made of 16-bit units, and an emoji is a pair of them. A cut inside a pair leaves half an emoji,
// which JSON.stringify writes as an escape and the app's decoder refuses, so the whole post is lost.
const strings = (value) =>
  typeof value === "string" ? [value] : value && typeof value === "object" ? Object.values(value).flatMap(strings) : [];
const wellFormed = (value) => strings(value).every((s) => s === s.toWellFormed());

test("a text with an emoji across each cut gives rows whose every string is well formed", () => {
  const room = new Room(0);
  const ALL = { has: () => true };
  const e = "🤖";
  // One block of 560 units whose emoji spans unit 159-160, the end of the first 160 and, 400 from the end, the start of the last 400.
  room.take({ t: 1, ev: "chunk", agent: "main", chunk: { kind: "text", index: 0, text: `${"x".repeat(159)}${e}${"y".repeat(399)}` } });
  let main = room.statements(ALL).find((s) => s.id === "main");
  assert.ok(wellFormed(main), "the block in progress is cut inside an emoji");
  assert.equal(main.doing.writing.head, "x".repeat(159));
  assert.equal(main.doing.writing.tail, "y".repeat(399));
  // The shown head holds 320 units, and the said head 1200: both end inside an emoji.
  room.take({ t: 3, ev: "chunk", agent: "main", chunk: { kind: "text", index: 1, text: `${"x".repeat(319)}${e}z` } });
  main = room.statements(ALL).find((s) => s.id === "main");
  assert.ok(wellFormed(main), "the shown head is cut inside an emoji");
  room.take({ t: 5, ev: "chunk", agent: "main", chunk: { kind: "text", index: 2, text: `${"x".repeat(1199)}${e}z` } });
  room.take({ t: 6, ev: "chunk", agent: "main", chunk: { kind: "text", index: 3, text: "next" } });
  // A launch's caption is cut to 160, a failure to 400, an answer's first sentence to 240.
  room.take({ t: 7, ev: "spawn", agent: "a1", parent: "main", kind: "subagent", name: null, description: `${"x".repeat(158)}${e}z`, type: null, brief: "Go." });
  room.take({ t: 8, ev: "failure", agent: "a1", text: `${"x".repeat(398)}${e}z` });
  room.take({ t: 9, ev: "report", agent: "a1", status: "finished", text: `${"x".repeat(238)}${e}z` });
  room.take({ t: 10, ev: "roster", agents: [{ id: "a1", kind: "subagent", parent: "main", name: null, description: null, type: null, status: "completed", model: null, effort: null, tokens: null, window: null, startedAt: 7, lastAt: null }] });
  const sent = room.statements(ALL);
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
