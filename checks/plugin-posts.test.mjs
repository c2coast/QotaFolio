// The mod posts the whole Room, protocol 2: before each post it reads Claude Code's own list of agents, and the post
// names the main loop and every agent in that list, each as the list says it. The app's answer names the agents whose
// lines it lacks, and the next post carries them. It runs on the harness of plugin.test.mjs. Each expected value is
// worked out by hand from the list and the answers a test gives, and the head of kit/room/Said.swift is the contract.
import assert from "node:assert/strict";
import { test } from "node:test";
import { VERSION } from "../plugin/mod/register.ts";
import { ROOM_TOOL } from "../plugin/mod/tools.ts";
import { entry, hook, mac, settle, begin, spawn, refused, clock, now } from "./plugin-harness.mjs";

const no = async () => assert.fail("no usage asked");
const answers = (...want) => async () => ({ status: 200, text: JSON.stringify({ want: want.shift() ?? [] }) });
/** Fires the timers that wait, as the clock reaches them, a few rounds. */
const drain = async (state, rounds = 5) => {
  for (let i = 0; i < rounds; i++) {
    await settle();
    for (const fire of state.calls.timers.splice(0)) fire();
  }
  await settle();
};
const posts = (state) => state.calls.fetch.filter((f) => f.url.endsWith("/v2/session"));
const row = (post, id) => post.body.agents.find((a) => a.id === id);

test("each post goes to /v2/session with a 300 ms wait, says when this copy of the mod started, and one at most is in flight", async () => {
  const state = mac({ run: no });
  await begin(state);
  for (const id of ["a1", "a2", "a3"]) await spawn(state, id);
  await settle();
  assert.equal(state.calls.fetch.length, 1, "a paused app holds one post, and the session goes on");
  const [{ url, init, body }] = state.calls.fetch;
  assert.deepEqual([url, init.method, init.timeoutMs], ["http://qotafolio/v2/session", "POST", 300]);
  const { loaded, ...session } = body.session;
  assert.deepEqual(session, { id: "session-1", name: null, cwd: "/work", claudeCode: "2.1.334", plugin: VERSION });
  assert.ok(Number.isInteger(loaded) && loaded > 1_796_000_000_000 && loaded <= now(), `loaded is ${loaded}`);
  assert.deepEqual(body.agents.map((a) => a.id), ["main"]);
});

test("a post names the main loop and every agent in Claude Code's list, each as the list says it, also agents the mod never heard of", async () => {
  // As after the mod was loaded again: an agent whose request came back, one that waits on its own agent and was set
  // high, and one that finished, whose end the mod did not hear. The times are Claude Code 2.1.341's.
  const list = [
    entry("a1", { model: "claude-opus-5-5", tokenCount: 7874, contextWindowSize: 1_000_000, lastRequest: { at: 1_796_989_261_556, model: "claude-sonnet-5-5", effort: "low" } }),
    entry("a2", { status: "waiting", effort: "high" }),
    entry("a3", { parentId: "a2", status: "completed", lastRequest: { at: 1_796_989_262_000, model: "claude-haiku-5-5", effort: "medium" } }),
  ];
  const state = mac({ run: no, fetch: answers(), list });
  await begin(state);
  assert.equal(state.calls.lists, 1, "the list is read once, before the post");
  const same = { kind: "subagent", name: null, type: "general-purpose", startedAt: 1_796_989_261_000, failure: null, text: 0 };
  assert.deepEqual(posts(state)[0].body.agents.slice(1), [
    { ...same, id: "a1", parent: "main", description: "agent a1", model: "claude-sonnet-5-5", effort: "low", context: { tokens: 7874, window: 1_000_000 }, status: "running", doing: null, endedAt: null },
    { ...same, id: "a2", parent: "main", description: "agent a2", model: null, effort: "high", context: null, status: "waiting", doing: null, endedAt: null },
    { ...same, id: "a3", parent: "a2", description: "agent a3", model: "claude-haiku-5-5", effort: "medium", context: null, status: "finished", doing: { phase: "ended", since: 1_796_989_262_000, tool: null, writing: null }, endedAt: 1_796_989_262_000 },
  ]);
});

test("a count of 0 tokens in the list is a context no request has measured yet, and a post says none", async () => {
  // Claude Code 2.1.341 lists tokenCount 0 for an agent until its first request comes back, and for a teammate in a pane.
  const list = [entry("a1", { tokenCount: 0, contextWindowSize: 1_000_000 }), entry("a2", { tokenCount: 2000, contextWindowSize: 1_000_000 })];
  const state = mac({ run: no, fetch: answers(), list });
  await begin(state);
  assert.deepEqual(posts(state)[0].body.agents.slice(1).map((a) => a.context), [null, { tokens: 2000, window: 1_000_000 }]);
});

test("a post carries the lines whose change it first says, and the app's answer wants them again after a post that failed", async () => {
  const replies = [answers(), refused("$.http.fetch(...) over hub.sock aborted: no complete answer within 300ms"), answers(["main"]), answers()];
  const state = mac({ run: no, fetch: () => (replies.shift() ?? answers())() });
  await begin(state);
  await hook("turn.start")(state.$, { text: "Find where the export spends its time." }, async (e) => e);
  await drain(state);
  const said = posts(state).map((p) => p.body.agents.map((a) => `${a.id} ${a.text}${a.lines ? ` ${a.lines.map((l) => l.text)}` : ""}`).join());
  // The start's post. The prompt's, which carries the line it adds and fails. A second later the same Room, whose line
  // the app lacks, so its answer wants it, and at once the post with it.
  assert.deepEqual(said, ["main 0", "main 1 Find where the export spends its time.", "main 1", "main 1 Find where the export spends its time."]);
});

test("the post that names an agent once more after the list let it go is made again, with its lines, until one is answered", async () => {
  const replies = [answers(), answers(), answers(), refused("$.http.fetch(...) over hub.sock aborted: no complete answer within 300ms"), answers()];
  const state = mac({ run: no, fetch: () => (replies.shift() ?? answers())() });
  await begin(state);
  await spawn(state, "a1");
  await drain(state, 1);
  await hook("agent.report")(state.$, { agentId: "a1", status: "completed", text: "Done." }, async (e) => e);
  await settle();
  state.list.splice(0); // a headless session's list lets it go, never saying it ended
  await drain(state, 1); // the second's post, which fails
  await drain(state, 1); // a second later, answered
  await hook("turn.start")(state.$, { text: "Go on." }, async (e) => e);
  await drain(state);
  const a1 = posts(state).map((p) => row(p, "a1")).map((a) => (a ? `${a.status}${a.lines ? ` ${a.lines.map((l) => l.text)}` : ""}` : "none"));
  assert.deepEqual(a1, ["none", "running Go.", "finished", "finished Go.", "finished Go.", "none"]);
});

test("an answer that says a newer copy of the mod has the seat ends this copy's posts", async () => {
  const state = mac({ run: no, fetch: async () => ({ status: 200, text: '{"want":["main"],"older":true}' }), list: [entry("a1")] });
  await begin(state);
  await spawn(state, "a2");
  await drain(state);
  assert.deepEqual([posts(state).length, state.calls.timers.length], [1, 0]);
});

test("an app older than this plugin answers 410: the mod asks again at a change thirty seconds on, and posts the whole Room once it is answered", async () => {
  let updated = false;
  const state = mac({
    run: no,
    fetch: async (url) =>
      url.includes("/v1/room") ? { status: 200, text: "room · 2 agents\n" }
        : updated ? { status: 200, text: '{"want":[]}' } : { status: 410, text: "QotaFolio reads protocol 1.\n" },
  });
  const room = hook("tool.call", ROOM_TOOL);
  await begin(state);
  // The room tool asks the app again, and says why there is no room while the app answers 410.
  assert.deepEqual(await room(state.$, {}, null), { result: "QotaFolio is older than this plugin and must be updated before the room can be read." });
  await spawn(state, "a1");
  await drain(state);
  assert.equal(posts(state).length, 2, "within the thirty seconds a change posts nothing");
  clock.offset += 30_000;
  updated = true; // the person installs the new QotaFolio
  await spawn(state, "a2");
  await settle();
  assert.deepEqual(posts(state).map((p) => p.body.agents.map((a) => a.id).join()), ["main", "main", "main,a1,a2"]);
  assert.deepEqual(await room(state.$, {}, null), { result: "room · 2 agents\n" });
});

test("while an agent of the list is at work a post goes once a second, the report's post says the end the mod heard, and then none goes", async () => {
  const state = mac({ run: no, fetch: answers() });
  await begin(state);
  await spawn(state, "a1");
  assert.deepEqual(state.calls.timers.map((t) => t.ms), [100], "the next post waits for the gap between posts");
  await drain(state, 1);
  assert.deepEqual(state.calls.timers.filter((t) => !t.cancelled).map((t) => t.ms), [1000], "a1 is at work: the next post in a second");
  // Inside the agent.report hook Claude Code's list still says running, and just after it says completed.
  await hook("agent.report")(state.$, { agentId: "a1", status: "completed", text: "Done. All of it." }, async (e) => e);
  await settle();
  state.list[0].status = "completed";
  await drain(state, 1);
  await drain(state);
  const said = posts(state).map((p) => row(p, "a1")).filter(Boolean).map((a) => `${a.status} ${a.doing.phase}`);
  // The list says running inside the hook: the end the mod heard goes in that post, and the next says the list's end.
  assert.deepEqual(said, ["running calling", "finished ended", "finished ended"]);
  const ended = posts(state).at(-1);
  assert.equal(row(ended, "a1").endedAt, row(ended, "a1").doing.since, "it ended when the mod heard the report");
  assert.equal(state.calls.timers.filter((t) => !t.cancelled).length, 0, "no agent works: no post waits");
});

test("a post that fails is made again a second later, from the list as it is then", async () => {
  const replies = [refused("$.http.fetch(...) over hub.sock failed: ENOENT: ENOENT"), answers()];
  const state = mac({ run: no, fetch: () => replies.shift()() });
  await begin(state);
  state.list.push(entry("a1", { status: "idle" }));
  assert.deepEqual(state.calls.timers.map((t) => t.ms), [1000]);
  await drain(state, 1);
  assert.deepEqual(posts(state).map((p) => p.body.agents.map((a) => a.id).join()), ["main", "main,a1"]);
  assert.equal(state.calls.lists, 2);
});

test("a post that fails is made again a second later, also when an agent's end came while it was being made or while it was on its way", async () => {
  // The app is closed. An end asks for a post at once, and the one that fails has said it: the next waits its second.
  for (const when of ["while it is made", "while it is on its way"]) {
    const ends = () => hook("agent.report")(state.$, { agentId: "a1", status: "completed", text: "Done." }, async (e) => e);
    const gone = refused("$.http.fetch(...) over hub.sock failed: ENOENT: ENOENT");
    const state = mac({ run: no, fetch: async () => (when === "while it is on its way" && posts(state).length === 1 && (await ends()), gone()), list: [entry("a1")] });
    const read = state.$.agent.list;
    // The end comes as the first post reads Claude Code's list, before the post is made.
    if (when === "while it is made") state.$.agent.list = async () => ((state.$.agent.list = read), await ends(), read());
    await begin(state);
    assert.equal(posts(state).length, 1, `an end ${when}: no post goes before the second has passed`);
    assert.deepEqual(state.calls.timers.filter((t) => !t.cancelled).map((t) => t.ms), [1000], when);
  }
});

test("a post the app refuses with 400 is not made again until something changes", async () => {
  const replies = [async () => ({ status: 400, text: "The post does not read as a session.\n" }), answers()];
  const state = mac({ run: no, fetch: () => replies.shift()() });
  await begin(state);
  assert.deepEqual([posts(state).length, state.calls.timers.length], [1, 0]);
  state.list.push(entry("a1", { status: "idle" }));
  await hook("turn.start")(state.$, { text: "Go on." }, async (e) => e);
  await drain(state);
  assert.deepEqual(posts(state).map((p) => p.body.agents.map((a) => a.id).join()), ["main", "main,a1"]);
});

test("a row that holds half an emoji is posted as a body that holds none", async () => {
  // Half of 🤖, however it got into the text: Swift's JSONDecoder refuses the row for it.
  const state = mac({ run: no, fetch: answers(), list: [entry("a1", { description: "half \ud83e of one" })] });
  await begin(state);
  const raw = state.calls.fetch.map((f) => f.init.body).join("");
  assert.ok(raw.includes("half"), "the post went out");
  assert.ok(!/\\ud[89ab][0-9a-f]{2}(?!\\ud[c-f])/i.test(raw), `the body holds half an emoji as an escape: ${raw.slice(0, 300)}`);
  assert.equal(row(posts(state)[0], "a1").description, "half � of one");
});

test("a session started again in this copy of the mod retires the Room it had: only the new session posts", async () => {
  // Every post also reads the conversation's id, so the id follows the starts and not the calls.
  let started = 0;
  const state = mac({ run: no, fetch: answers(), session: { id: async () => `session-${started}` } });
  started++;
  await begin(state);
  await spawn(state, "a1");
  await settle();
  const before = posts(state).length;
  started++;
  await begin(state);
  await drain(state);
  const after = posts(state).slice(before).map((p) => p.body.session.id);
  assert.ok(after.length > 0 && after.every((id) => id === "session-2"), `the posts after the start name ${after}`);
});
