// The mod says what each turn of the session and of its agents took, in `work` beside the Room in the post it already
// sends, and says it again until the app has taken it. The contract is the head of kit/room/Said.swift, and work.ts holds
// the rules. Each test loads a copy of the mod of its own on the harness, and raises Claude Code's events in the order in
// which 2.1.332 and 2.1.358 raise them: an agent's turn.start comes before its spawn is back, and the lead's stop after it.
// Every expected value is worked out by hand from the events that the test raises.
import assert from "node:assert/strict";
import { test } from "node:test";
import { clock, cost, drain, entry, last, load, posts, said, session, settle } from "./plugin-harness.mjs";

const NOTICE = "<task-notification>\n<task-id>w1</task-id>\n</task-notification>";
// What Claude Code 2.1.332 and 2.1.358 write over the notice that wakes an agent, and not over the main loop's.
const FRAME = "[SYSTEM NOTIFICATION - NOT USER INPUT]\nThis is an automated background-task event, NOT a message from the user.\n\n";
const mate = (from, text) => `<teammate-message teammate_id="${from}" color="blue">\n${text}\n</teammate-message>`;

test("a prompt whose main loop launches two agents and reads their answers is three turns, each whole", async () => {
  const { state, cc } = await session();
  const t0 = Date.now();
  await cc.start("m1", "Find the slow part.");
  // The one message launches both. Main has begun one request, this one, at each launch and at each agent's end.
  await cc.step("m1", 0, cost(10, 0, 18_000, 0, 250), {
    calls: 2,
    during: async () => {
      for (const [id, turn, prompt] of [["a1", "t1", "Read the exporter."], ["a2", "t2", "Time it."]])
        await cc.spawn(id, prompt, { before: () => cc.start(turn, prompt, id), subagentType: "Explore", background: id === "a2" });
    },
  });
  clock.offset += 1_000;
  await cc.step("t1", 0, cost(5, 9_000, 0, 700, 60), { agent: "a1", calls: 3 });
  await cc.step("t2", 0, cost(4, 8_000, 0, 0, 40), { agent: "a2" });
  await cc.step("t1", 1, cost(7, 2_000, 0, 9_700, 240, { model: "claude-haiku-5-5" }), { agent: "a1", effort: "low", calls: 1 });
  clock.offset += 500;
  await cc.end("t1", "The parser is slow.", { agent: "a1" });
  await cc.end("t2", "", { agent: "a2", reason: "aborted" });
  await cc.step("m1", 1, cost(4, 0, 600, 18_000, 160));
  clock.offset += 500;
  await cc.end("m1", "The parser.");
  await drain(state);
  // m1 read 10 + 18,000 at its first request, and 4 + 600 + 18,000 at its last.
  assert.deepEqual(last(state, "m1"), {
    turn: "m1", conversation: "session-1", agent: "main", kind: "main", opened: "person", whole: true, model: "claude-opus-5-6", effort: "high",
    startedAt: t0, endedAt: t0 + 2_000, outcome: "answer", requests: 2, first: 18_010, last: 18_604,
    input: 14, written5m: 0, written1h: 18_600, read: 18_000, output: 410, steps: 2, firstRead: 0, lastOutput: 160,
  });
  // t1 read 5 + 9,000 + 700 of the cache, then 7 + 2,000 + 9,700, and asked for 3 tool calls and then 1. "Read the exporter." is 18 long, and "The parser is slow." 19.
  assert.deepEqual(last(state, "t1"), {
    turn: "t1", conversation: "session-1", agent: "a1", parent: "main", kind: "subagent", type: "Explore", background: false, opened: "launch", whole: true,
    model: "claude-haiku-5-5", effort: "low", startedAt: t0, endedAt: t0 + 1_500, outcome: "answer", requests: 2, first: 9_705, last: 11_707,
    input: 12, written5m: 11_000, written1h: 0, read: 10_400, output: 300, steps: 4, firstRead: 700, lastOutput: 240, answerChars: 19, parentAtStart: 1, parentAtEnd: 1, briefChars: 18,
  });
  assert.deepEqual(last(state, "t2"), {
    turn: "t2", conversation: "session-1", agent: "a2", parent: "main", kind: "subagent", type: "Explore", background: true, opened: "launch", whole: true,
    model: "claude-opus-5-6", effort: "high", startedAt: t0, endedAt: t0 + 1_500, outcome: "aborted", requests: 1, first: 8_004, last: 8_004,
    input: 4, written5m: 8_000, written1h: 0, read: 0, output: 40, steps: 0, firstRead: 0, lastOutput: 40, answerChars: 0, parentAtStart: 1, parentAtEnd: 1, briefChars: 8,
  });
  // The app has taken every turn's last change, so a post after it carries none.
  const before = said(state).length;
  await cc.raise("session.end", { reason: "other" });
  assert.equal(said(state).length, before);
  assert.ok(!("work" in posts(state).at(-1)));
});

test("an agent written to again has a turn for each wake, called by what woke it, and its row says it was resumed", async () => {
  const { state, cc } = await session();
  const wake = async (turn, text) => {
    await cc.spawn("a1", text, { resume: { agentId: "a1" }, before: () => cc.start(turn, text, "a1") });
    await cc.step(turn, 0, cost(1, 0, 0, 0, 1), { agent: "a1" });
    await cc.end(turn, "Done.", { agent: "a1" });
    await drain(state);
  };
  await cc.start("m1", "Go.");
  await cc.step("m1", 0, cost(1, 0, 0, 0, 1), { during: () => cc.spawn("a1", "Look.", { before: () => cc.start("t1", "Look.", "a1") }) });
  await cc.step("t1", 0, cost(1, 0, 0, 0, 1), { agent: "a1" });
  await drain(state);
  assert.ok(posts(state).every((p) => p.agents.every((a) => !("resumed" in a))), "no agent was resumed yet");
  // Claude Code raises the spawn for a message, for the notice of the agent's own agent, twice, and for a turn it continues.
  await wake("t2", "Look again.");
  await wake("t3", FRAME + NOTICE);
  await wake("t4", NOTICE);
  await wake("t5", "");
  await wake("t6", `${FRAME}Something else.`);
  const woke = ["t1", "t2", "t3", "t4", "t5", "t6"].map((t) => last(state, t, "opened", "briefChars"));
  assert.deepEqual(woke, [{ opened: "launch", briefChars: 5 }, { opened: "message" }, { opened: "report" }, { opened: "report" }, {}, {}]);
  assert.deepEqual(posts(state).at(-1).agents.map((a) => [a.id, a.resumed]), [["main", undefined], ["a1", true]]);
});

test("a post that falls before the resume comes back says that the agent was resumed, and a resume that is refused opens no turn", async () => {
  const { state, cc } = await session();
  // The list has the woken agent, with its whole past cost, while another plugin's hook still holds the spawn.
  state.list.push(entry("a1", { cost: { usd: 5 } }));
  await cc.spawn("a1", "Again.", { resume: { agentId: "a1" }, before: async () => {
    await cc.raise("session.measure", { rateLimits: [{ kind: "seven_day", resetsAt: "2026-12-13T10:00:00.000Z" }] });
    await drain(state);
    assert.deepEqual(posts(state).at(-1).agents.slice(1).map((a) => [a.id, a.cost, a.resumed]), [["a1", 5, true]]);
  } });
  await cc.raise("agent.spawn", { resume: { agentId: "a2" }, prompt: "You too." }, async () => ({ deny: "no" }));
  await drain(state);
  assert.deepEqual(said(state), []);
});

test("an agent that an agent launched has its launcher's count, and not the main loop's", async () => {
  const { state, cc } = await session();
  await cc.start("m1", "Go.");
  for (let i = 0; i < 6; i++) await cc.step("m1", i, cost(1, 0, 0, 0, 1), { during: async () => i === 5 && cc.spawn("a1", "Lead.", { before: () => cc.start("t1", "Lead.", "a1") }) });
  await cc.step("t1", 0, cost(1, 0, 0, 0, 1), { agent: "a1" });
  // a1 has begun two requests when it launches a2, and a third while a2 works.
  await cc.step("t1", 1, cost(1, 0, 0, 0, 1), { agent: "a1", during: () => cc.spawn("a2", "Help.", { parentAgentId: "a1", before: () => cc.start("t2", "Help.", "a2") }) });
  await cc.step("t2", 0, cost(1, 0, 0, 0, 1), { agent: "a2" });
  await cc.step("t1", 2, cost(1, 0, 0, 0, 1), { agent: "a1" });
  await cc.end("t2", "Helped.", { agent: "a2" });
  await drain(state);
  assert.deepEqual(last(state, "t2", "parent", "parentAtStart", "parentAtEnd"), { parent: "a1", parentAtStart: 2, parentAtEnd: 3 });
  assert.deepEqual(last(state, "t1", "parent", "parentAtStart"), { parent: "main", parentAtStart: 6 });
});

test("a workflow's agents say its run, never that the launch waited, and a launch that no tool call made has no length", async () => {
  const { state, cc } = await session();
  await cc.start("m1", "Go.");
  await cc.step("m1", 0, cost(1, 0, 0, 0, 1));
  // Claude Code lists no agent of a workflow, and its turn's text is the brief inside the harness's own words.
  for (const [id, turn] of [["w1", "t1"], ["w2", "t2"]]) {
    await cc.spawn(id, "First part.", { listed: false, workflow: { runId: "wf_1", agentIndex: 1 }, subagentType: "workflow-subagent", before: () => cc.start(turn, "[Workflow harness] First part.", id) });
    await cc.step(turn, 0, cost(1, 0, 0, 0, 1), { agent: id });
    await cc.end(turn, "ok", { agent: id });
  }
  // The turn of this one begins after its launch is back.
  await cc.spawn("f1", "what I typed", { tool_use_id: "", fork: true, background: true });
  await cc.start("t3", "what I typed", "f1");
  await cc.step("t3", 0, cost(1, 0, 0, 0, 1), { agent: "f1" });
  await drain(state);
  const flow = { parent: "main", kind: "workflow", type: "workflow-subagent", workflow: "wf_1", opened: "launch", briefChars: 11 }, of = ["parent", "kind", "type", "workflow", "background", "opened", "briefChars"];
  assert.deepEqual([last(state, "t1", ...of), last(state, "t2", ...of)], [flow, flow]);
  assert.deepEqual(last(state, "t3", ...of), { parent: "main", kind: "subagent", type: "general-purpose", background: true, opened: "launch" });
});

test("a stop that says no usage counts nothing, and a turn with no answered request is not said", async () => {
  const { state, cc } = await session();
  await cc.start("m1", "Go.");
  await cc.step("m1", 0, cost(3, 0, 0, 0, 2));
  await cc.step("m1", 1, null);
  await cc.end("m1", "", { reason: "aborted" });
  await cc.start("m2", "Again.");
  await cc.step("m2", 0, null);
  await cc.end("m2", "", { reason: "error" });
  await drain(state);
  assert.deepEqual(last(state, "m1", "requests", "first", "last", "input", "output", "outcome"), { requests: 1, first: 3, last: 3, input: 3, output: 2, outcome: "aborted" });
  assert.equal(last(state, "m2"), undefined);
});

test("a request whose stream broke, which Claude Code asks again without streaming, is counted once, from the step's own answer", async () => {
  const { state, cc } = await session();
  await cc.start("m1", "Go.");
  await cc.step("m1", 0, cost(3, 0, 0, 0, 2));
  await cc.step("m1", 1, cost(5, 0, 0, 0, 4), { broken: true, calls: 2 });
  await cc.step("m1", 2, cost(7, 0, 0, 0, 6));
  await cc.end("m1", "Done.");
  await drain(state);
  // 3 + 5 + 7 = 15 tokens in, and 2 + 4 + 6 = 12 out.
  assert.deepEqual(last(state, "m1", "requests", "first", "last", "input", "output", "steps", "lastOutput", "whole"), { requests: 3, first: 3, last: 7, input: 15, output: 12, steps: 2, lastOutput: 6, whole: true });
});

test("a turn whose answers list no tool calls leaves its steps out, and a request with no answer adds none", async () => {
  const { state, cc } = await session();
  await cc.start("m1", "Go.");
  await cc.step("m1", 0, cost(3, 0, 0, 0, 2), { calls: null });
  await cc.end("m1", "Done.");
  await cc.start("m2", "Again.");
  await cc.step("m2", 0, cost(3, 0, 0, 0, 2), { calls: 2 });
  await cc.step("m2", 1, null);
  await cc.end("m2", "", { reason: "aborted" });
  await drain(state);
  assert.deepEqual([last(state, "m1", "steps", "lastOutput"), last(state, "m2", "steps", "lastOutput")], [{ lastOutput: 2 }, { steps: 2, lastOutput: 2 }]);
});

test("cache writes whose length of life is not said count as five minutes", async () => {
  const { state, cc } = await session();
  await cc.start("m1", "Go.");
  await cc.step("m1", 0, cost(0, 300, 200, 0, 0, { cache_creation_input_tokens: 700 })); // 200 for an hour, 300 for five minutes, 200 not named
  await cc.step("m1", 1, { input_tokens: 1, output_tokens: 1, cache_creation_input_tokens: 50, model: "claude-opus-5-6" });
  await drain(state);
  assert.deepEqual(last(state, "m1", "first", "written5m", "written1h", "read"), { first: 700, written5m: 550, written1h: 200, read: 0 });
});

test("what woke the main loop is read from the text alone: a message that lands in a running turn changes no later word", async () => {
  const { state, cc } = await session();
  const cross = '<cross-session-message from="peer">\nHello.\n</cross-session-message>';
  const texts = [
    ["Fix the export.", "person"], [NOTICE, "report"], [mate("researcher", "I am done."), "message"], [cross, "message"], [`${FRAME}A mail.`, undefined],
    [`Another Claude session sent a message:\n${cross}`, "message"], ["What does <teammate-message mean?", "person"], ["", undefined],
  ];
  for (const [i, [text, opened]] of texts.entries()) {
    await cc.start(`m${i}`, text);
    // It comes while the turn runs, and opens none. A prompt that a person sends from his phone comes the same way.
    await cc.raise("session.receive", { origin: { kind: "bridge" }, text: "What does <teammate-message mean?" });
    await cc.step(`m${i}`, 0, cost(1, 0, 0, 0, 1));
    await cc.end(`m${i}`, "ok");
    await drain(state);
    assert.equal(last(state, `m${i}`).opened, opened, text);
  }
});

test("a teammate's own process: its first turn is its launch, with its lead's message as its brief, in a session that has cost nothing", async () => {
  const brief = mate("team-lead", "Read it all."); // 12 characters inside the envelope
  const usage = (usd) => async () => ({ context: { window: 1_000_000 }, cost: { usd } });
  // The cost is read as the session starts, and can land after the first turn began.
  let land;
  const late = async () => (land ? { cost: { usd: 0 } } : new Promise((resolve) => (land = () => resolve({ cost: { usd: 0 } }))));
  for (const [read, first, want] of [
    [usage(0), brief, { opened: "launch", briefChars: 12 }],
    [late, brief, { opened: "launch", briefChars: 12 }],
    [usage(0.4), brief, { opened: "message" }], // a copy loaded into a pane at work
    [usage(0), mate("researcher", "I am done."), { opened: "message" }], // a lead, whose teammate writes first
    [async () => assert.fail("no usage to read"), brief, {}], // a cost that nobody knows, so neither word is said
  ]) {
    const { state, cc } = await session({ session: { usage: read } });
    await cc.start("m1", first);
    if (read === late) land();
    await settle();
    await cc.step("m1", 0, cost(1, 0, 0, 0, 1));
    await cc.end("m1", "ok");
    await cc.start("m2", brief); // a later message of its lead
    await cc.step("m2", 0, cost(1, 0, 0, 0, 1));
    await drain(state);
    assert.deepEqual([last(state, "m1", "opened", "briefChars"), last(state, "m2", "opened", "briefChars")], [want, { opened: "message" }]);
  }
});

test("a turn.start that comes after the turn's first request adds what woke it, and takes nothing away", async () => {
  const { state, cc } = await session();
  const t0 = Date.now();
  await cc.step("m1", 0, cost(1, 0, 0, 0, 1));
  clock.offset += 3_000;
  await cc.start("m1", "Go on.");
  await cc.step("m1", 1, cost(1, 0, 0, 0, 1));
  await drain(state);
  assert.deepEqual(last(state, "m1", "startedAt", "requests", "whole", "opened"), { startedAt: t0, requests: 2, whole: true, opened: "person" });
});

test("a turn says the conversation it began in, also when a /clear comes before the app has taken it", async () => {
  let id = "c1";
  const { state, cc } = await session({ session: { id: async () => id } });
  await cc.start("m1", "Go.");
  await settle();
  id = "c2";
  await cc.step("m1", 0, cost(1, 0, 0, 0, 1));
  await cc.end("m1", "ok");
  await cc.start("m2", "Go on.");
  await cc.step("m2", 0, cost(1, 0, 0, 0, 1));
  await drain(state);
  assert.deepEqual([last(state, "m1").conversation, last(state, "m2").conversation], ["c1", "c2"]);
});

test("a copy of the mod loaded in the middle says what it hears, takes each agent's kind from Claude Code's list, and calls no launch", async () => {
  const { state, cc } = await session();
  state.list.push(entry("a1", { parentId: "a9", type: "Explore" }), entry("mate-1", { teammateId: "researcher@team", type: "researcher" }));
  const t0 = Date.now();
  cc.load(await load());
  await cc.begin();
  // a1 is at its request 6 and w1, a workflow's agent, at its request 2. The teammate and a1 are then woken.
  await cc.step("t1", 6, cost(1, 0, 0, 0, 1), { agent: "a1" });
  await cc.step("t2", 2, cost(1, 0, 0, 0, 1), { agent: "w1" });
  await cc.end("t1", "Found.", { agent: "a1" });
  await cc.start("t3", "Look here.", "mate-1");
  await cc.step("t3", 0, cost(1, 0, 0, 0, 1), { agent: "mate-1" });
  await cc.start("t4", "And you.", "a1");
  await cc.step("t4", 0, cost(1, 0, 0, 0, 1), { agent: "a1" });
  await drain(state);
  const of = ["parent", "kind", "type", "workflow", "background", "opened", "whole", "requests", "outcome", "parentAtStart", "parentAtEnd", "conversation"], c = { requests: 1, conversation: "session-1" };
  assert.deepEqual(last(state, "t1", ...of), { ...c, parent: "a9", kind: "subagent", type: "Explore", whole: false, outcome: "answer" });
  assert.deepEqual(last(state, "t2", ...of), { ...c, kind: "workflow", whole: false });
  assert.deepEqual(last(state, "t3", ...of), { ...c, parent: "main", kind: "teammate", type: "researcher", whole: true });
  assert.deepEqual(last(state, "t4", ...of), { ...c, parent: "a9", kind: "subagent", type: "Explore", opened: "message", whole: true });
  assert.equal(last(state, "t1").startedAt, t0);
});

test("an agent whose kind nobody could say waits: a headless run's end has no list, and the list inside a report says it", async () => {
  const { state, cc } = await session();
  const read = state.$.agent.list;
  state.$.agent.list = async () => { throw new Error("qotafolio: $.agent.list is not available in this mode: no session is bound"); };
  await cc.step("t1", 3, cost(1, 0, 0, 0, 1), { agent: "a1" });
  await drain(state);
  assert.deepEqual(said(state), []);
  state.$.agent.list = read;
  state.list.push(entry("a1"));
  await cc.raise("agent.report", { agentId: "a1", status: "completed", text: "Done." }, async (e) => ((state.list.length = 0), e));
  await cc.end("t1", "Done.", { agent: "a1" });
  await drain(state);
  assert.deepEqual(last(state, "t1", "kind", "outcome"), { kind: "subagent", outcome: "answer" });
});
