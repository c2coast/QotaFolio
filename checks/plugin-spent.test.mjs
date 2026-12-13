// The mod says what the session and its agents have cost, in dollars, in the post it already sends: `session.cost` and
// `session.conversation` from the session's usage and id, read just after Claude Code's list, and `cost` on the row of
// each agent whose list entry says one. Each is there only when known, and a cost goes only as a finite number from 0
// to 1,000,000: the app reads anything else as not said. It runs on the harness of plugin.test.mjs. Each expected value
// is worked out by hand from the figures a test gives, Claude Code 2.1.341's own, and kit/room/Spent.swift holds the
// rule the app takes differences by.
import assert from "node:assert/strict";
import { test } from "node:test";
import { entry, hook, mac, settle, begin, spawn } from "./plugin-harness.mjs";

const no = async () => assert.fail("no usage asked");
const replied = async () => ({ status: 200, text: '{"want":[]}' });
const flush = async (state) => {
  for (let i = 0; i < 5; i++) {
    await settle();
    for (const fire of state.calls.timers.splice(0)) fire();
  }
  await settle();
};
const posts = (state) => state.calls.fetch.filter((f) => f.url.endsWith("/v2/session"));
const row = (post, id) => post.body.agents.find((a) => a.id === id);
const usage = (usd) => async () => ({ context: { window: 1000000 }, cost: { usd } });

test("a post carries the session's cost and its conversation, and an agent's row the cost of its list entry", async () => {
  // The three costs of Claude Code 2.1.341's run: the main loop and two agents came to 0.606140 together.
  const list = [entry("a1", { cost: { usd: 0.030278 } }), entry("a2", { cost: { usd: 0.0015226 } })];
  const state = mac({ run: no, fetch: replied, list, session: { usage: usage(0.606140) } });
  await begin(state);
  const [post] = posts(state);
  assert.equal(post.body.session.cost, 0.60614);
  assert.equal(post.body.session.conversation, "session-1");
  assert.equal(row(post, "a1").cost, 0.030278);
  assert.equal(row(post, "a2").cost, 0.0015226);
  assert.ok(!("cost" in row(post, "main")), "the main loop's own part is the app's to take, by subtraction");
});

test("a post with no cost says none: no key on the session, none on a row", async () => {
  // A teammate in a pane of its own has no cost in the list, and a build may give a usage with none.
  const list = [entry("a1"), entry("a2", { cost: undefined })];
  const state = mac({ run: no, fetch: replied, list });
  await begin(state);
  const [post] = posts(state);
  assert.ok(!("cost" in post.body.session) && !("conversation" in post.body.session), JSON.stringify(post.body.session));
  assert.ok(post.body.agents.every((a) => !("cost" in a)), "no row has a cost");
  assert.deepEqual(post.body.agents.map((a) => a.id), ["main", "a1", "a2"]);
});

test("a cost that is not a finite number from 0 to 1,000,000 is left out, and refuses no row and no post", async () => {
  const bad = [Infinity, -Infinity, NaN, -0.01, 1_000_000.01, "1.5", null, {}, true];
  for (const value of bad) {
    const state = mac({ run: no, fetch: replied, list: [entry("a1", { cost: { usd: value } }), entry("a2", { cost: { usd: 0.5 } })], session: { usage: usage(value) } });
    await begin(state);
    const [post] = posts(state);
    const what = String(value);
    assert.ok(post, `no post for ${what}`);
    assert.ok(!("cost" in post.body.session) && !("conversation" in post.body.session), `a session cost of ${what} was sent`);
    assert.ok(!("cost" in row(post, "a1")), `an agent's cost of ${what} was sent`);
    assert.equal(row(post, "a2").cost, 0.5, "the other row still says its cost");
  }
});

test("the ends of the range go: 0 and 1,000,000", async () => {
  const state = mac({ run: no, fetch: replied, list: [entry("a1", { cost: { usd: 0 } }), entry("a2", { cost: { usd: 1_000_000 } })], session: { usage: usage(1_000_000) } });
  await begin(state);
  const [post] = posts(state);
  assert.equal(post.body.session.cost, 1_000_000);
  assert.equal(row(post, "a1").cost, 0);
  assert.equal(row(post, "a2").cost, 1_000_000);
});

test("the conversation goes with the cost only: an id or a usage that cannot be read at the post leaves both out, and the post goes on", async () => {
  const gone = () => Promise.reject(new Error("no such call in this build"));
  // The start reads the id and the usage once, as it always did; it is the post's own read that fails.
  const once = (first, later) => { let reads = 0; return async () => (++reads === 1 ? first : later()); };
  const sessions = [
    { id: once("session-1", gone), usage: usage(1.5) },
    { id: async () => "session-1", usage: once({ context: { window: 1000000 } }, gone) },
  ];
  for (const session of sessions) {
    const state = mac({ run: no, fetch: replied, session });
    await begin(state);
    const [post] = posts(state);
    assert.ok(post, "the post went");
    assert.ok(!("cost" in post.body.session) && !("conversation" in post.body.session), JSON.stringify(post.body.session));
    assert.equal(post.body.session.id, "session-1");
  }
});

test("a conversation that changes between two posts is said as it is at each post, with the cost of that conversation", async () => {
  // The total was 0.3948 after a /clear and one turn; a /resume of the first conversation swapped in its stored 0.6064
  // and the turn after it made 0.6729. The id at each post is the one the session has then.
  let now = { id: "conv-clear", usd: 0.3948 };
  const state = mac({ run: no, fetch: replied, session: { id: async () => now.id, usage: async () => ({ context: { window: 1000000 }, cost: { usd: now.usd } }) } });
  await begin(state);
  now = { id: "conv-first", usd: 0.6729 };
  await spawn(state, "a1");
  await flush(state);
  const all = posts(state).map((p) => [p.body.session.id, p.body.session.conversation, p.body.session.cost]);
  assert.deepEqual(all[0], ["conv-clear", "conv-clear", 0.3948]);
  assert.deepEqual(all.at(-1), ["conv-clear", "conv-first", 0.6729], "the post names its session's first id, and the conversation it is in now");
});

test("an agent that finished keeps its cost in the post that says its end, after the list has let it go", async () => {
  const list = [entry("a1", { cost: { usd: 0.0961 } })];
  const state = mac({ run: no, fetch: replied, list });
  await begin(state);
  await hook("agent.report")(state.$, { agentId: "a1", status: "completed", text: "done" }, async (e) => e);
  state.list.length = 0; // Claude Code lets the agent go from its list
  await flush(state);
  const last = row(posts(state).at(-1), "a1");
  assert.ok(last, "the ended agent is still in a post");
  assert.equal(last.cost, 0.0961);
  assert.equal(last.status, "finished");
});

test("an agent whose last request came back after the post before its report is posted ended at the cost its list entry has inside the report", async () => {
  // aec322 of Claude Code 2.1.341's run: $0.0617 at the post before its report, then its last request, then the report,
  // inside which the list holds it at $0.0961, whole. A headless session's list lets it go just after, so no post's own
  // read of the list sees $0.0961, and the post that says the end has it from the read inside the report.
  const list = [entry("aec322", { cost: { usd: 0.0617 } })];
  const state = mac({ run: no, fetch: replied, list });
  await begin(state);
  state.list[0].cost = { usd: 0.0961 };
  // The report reaches its loop, and the list lets the agent go.
  await hook("agent.report")(state.$, { agentId: "aec322", status: "completed", text: "done" }, async (e) => ((state.list.length = 0), e));
  await flush(state);
  const ended = posts(state).map((p) => row(p, "aec322")).filter((a) => a?.status === "finished");
  assert.ok(ended.length > 0, "a post says the end");
  assert.deepEqual([...new Set(ended.map((a) => a.cost))], [0.0961]);
});

test("the session's end makes one last post, with the cost as it is then, before Claude Code's own end step", async () => {
  // A `-p` run's last answer came to $0.05466, and the run ends just after it: no event between posts the new total.
  let usd = 0.249360;
  const state = mac({ run: no, fetch: replied, session: { usage: async () => ({ context: { window: 1000000 }, cost: { usd } }) } });
  await begin(state);
  await flush(state);
  // At a `-p` run's end Claude Code 2.1.341 has no list to give, and the usage is still there: also to the post that the
  // main loop's last turn makes just before the session's end.
  state.$.agent.list = async () => { throw new Error("qotafolio: $.agent.list is not available in this mode: no session is bound"); };
  await hook("turn.complete")(state.$, {}, async (e) => e);
  await flush(state);
  usd = 0.304020;
  let before = null;
  await hook("session.end")(state.$, { reason: "other", sessionId: "session-1" }, async (e) => ((before = posts(state).at(-1)?.body.session.cost), e));
  assert.equal(before, 0.30402, "the end step runs after a post that says the last turn's cost");
  assert.deepEqual(posts(state).at(-1).body.agents.map((a) => a.id), ["main"], "the last post says the agents of the list taken before");
});

test("the session's last post is the one post on its way: a change while it waits goes after it", async () => {
  // Two posts on their way at once can reach the app in either order, and a cost that seems to fall starts the app's
  // reading over, so the rise between the two would count twice. The session ends while a post waits for the app; the
  // last post goes once it is answered, and an agent launched meanwhile is posted only after the last is answered.
  const held = [];
  const fetch = () => new Promise((answer) => held.push(() => answer({ status: 200, text: '{"want":[]}' })));
  const state = mac({ run: no, fetch });
  await begin(state);
  assert.equal(held.length, 1, "a post is on its way");
  const ended = hook("session.end")(state.$, { reason: "other", sessionId: "session-1" }, async (e) => e);
  held.shift()();
  await settle();
  assert.equal(held.length, 1, "the last post is on its way");
  await spawn(state, "a1");
  await flush(state);
  assert.equal(held.length, 1, "no second post goes while the last one is on its way");
  held.shift()();
  await ended;
});

test("an agent whose end comes while a post that says it at work is on its way is said ended in a post after it", async () => {
  // The cast cards-8 on Claude Code 2.1.346, headless: owners ends while the post that says it at work at $0.20032 is on
  // its way, inside its report the list holds it at $0.30048, and the next report's list no longer names it. The answer
  // to the post on its way does not let its last entry go, because that post did not say its end.
  const held = [];
  const fetch = () => new Promise((answer) => held.push(() => answer({ status: 200, text: '{"want":[]}' })));
  const list = [entry("owners", { cost: { usd: 0.20032 } }), entry("tickets", { cost: { usd: 4.00864 } })];
  const state = mac({ run: no, fetch, list });
  await begin(state);
  assert.equal(held.length, 1, "a post is on its way");
  state.list[0].cost = { usd: 0.30048 };
  await hook("agent.report")(state.$, { agentId: "owners", status: "completed", text: "done" }, async (e) => (state.list.splice(0, 1), e));
  await hook("agent.report")(state.$, { agentId: "tickets", status: "completed", text: "done" }, async (e) => e);
  for (let i = 0; i < 5; i++) {
    while (held.length) held.shift()();
    await flush(state);
  }
  const ended = posts(state).map((p) => row(p, "owners")).filter((a) => a?.status === "finished");
  assert.ok(ended.length > 0, "a post says the end of owners");
  assert.equal(ended[0].cost, 0.30048);
});
