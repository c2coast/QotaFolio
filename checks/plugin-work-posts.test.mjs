// How a post carries what each turn took, on the harness of plugin-work.test.mjs: a turn is said again until the app has
// taken it, at most fifty to a post, and an app that does not know the field gets one post of it in thirty seconds. The
// record stops at a thousand turns, and a fault in it reaches neither the session nor the Room. The rule is work.ts's and
// hub.ts's, and every expected value is worked out by hand from the events that the test raises.
import assert from "node:assert/strict";
import { inspect } from "node:util";
import { test } from "node:test";
import { KEPT, Work } from "../plugin/mod/work.ts";
import { TOOK, clock, cost, drain, last, posts, refused, said, session, settle } from "./plugin-harness.mjs";

test("a post that fails keeps its turns, and a turn that changes while a post is on its way is said again", async () => {
  const held = [];
  const { state, cc } = await session({ fetch: () => new Promise((resolve, reject) => held.push({ resolve, reject })) });
  held.shift().resolve(TOOK());
  await cc.start("m1", "Go.");
  await cc.step("m1", 0, cost(1, 0, 0, 0, 1));
  await drain(state, 1);
  held.shift().reject(new Error("$.http.fetch(...) over hub.sock failed: ENOENT: ENOENT"));
  await drain(state, 1);
  assert.deepEqual(said(state).map((t) => t.requests), [1, 1], "the post a second later says it again");
  await cc.step("m1", 1, cost(1, 0, 0, 0, 1));
  held.shift().resolve(TOOK());
  await drain(state, 1);
  assert.deepEqual(said(state).map((t) => t.requests), [1, 1, 2]);
  held.shift().resolve(TOOK());
  await drain(state, 1);
  await cc.raise("session.measure", { rateLimits: [{ kind: "seven_day", resetsAt: "2026-12-13T10:00:00.000Z" }] });
  await drain(state, 1);
  assert.deepEqual([posts(state).length, said(state).length], [5, 3], "the app took the last change");
});

test("an app that does not know the field gets it in one post, again after thirty seconds, and in the session's last post", async () => {
  const { state, cc } = await session({ fetch: async () => ({ status: 200, text: '{"want":[]}' }) });
  const carried = () => posts(state).map((p) => (p.work ?? []).length);
  await cc.start("m1", "Go.");
  // The start's post carries none, and starts no wait: the next one carries the turn.
  for (let i = 0; i < 4; i++) {
    await cc.step("m1", i, cost(1, 0, 0, 0, 1));
    await drain(state, 2);
  }
  assert.equal(carried().reduce((a, b) => a + b), 1);
  clock.offset += 30_000;
  await cc.step("m1", 4, cost(1, 0, 0, 0, 1));
  await drain(state, 2);
  assert.deepEqual([last(state, "m1").requests, carried().reduce((a, b) => a + b)], [5, 2]);
  await cc.end("m1", "ok");
  await cc.raise("session.end", { reason: "other" });
  assert.deepEqual([carried().at(-1), last(state, "m1").outcome], [1, "answer"]);
});

/** A session whose app is closed until 120 turns wait, and then answers as `then` does. */
async function backlog(then) {
  let answer = refused("$.http.fetch(...) over hub.sock failed: ENOENT: ENOENT");
  const { state, cc } = await session({ fetch: () => answer() });
  for (let i = 0; i < 120; i++) {
    await cc.start(`m${i}`, "Go.");
    await cc.step(`m${i}`, 0, cost(1, 0, 0, 0, 1));
    await cc.end(`m${i}`, "ok");
  }
  await settle();
  const before = posts(state).length;
  answer = then;
  await drain(state, 6);
  return posts(state).slice(before).map((p) => p.work ?? []);
}

test("120 turns that waited go in three posts, oldest first, and an app that refuses the posts gets no more of them for it", async () => {
  const sent = await backlog(TOOK);
  assert.deepEqual(sent.map((w) => [w.length, w[0]?.turn]), [[50, "m0"], [50, "m50"], [20, "m100"]]);
  const refusing = await backlog(async () => ({ status: 400, text: "The post does not read as a session.\n" }));
  assert.deepEqual(refusing.map((w) => w.length), [50]);
});

test("an answer that a newer copy has the seat ends this copy's posts, and its app has taken the work of that post", async () => {
  const { state, cc } = await session({ fetch: async (_, init) => ({ status: 200, text: JSON.parse(init.body).work ? '{"want":[],"older":true,"work":true}' : '{"want":[]}' }) });
  await cc.start("m1", "Go.");
  await cc.step("m1", 0, cost(1, 0, 0, 0, 1));
  await drain(state);
  await cc.end("m1", "ok");
  await drain(state);
  assert.equal(said(state).length, 1);
});

test("a fault in the record of turns reaches neither the session nor the Room", async () => {
  // The conversation cannot be read, and an agent's usage breaks what reads it.
  let reads = 0;
  const { state, cc } = await session({ session: { id: async () => (reads++ > 1 ? assert.fail("no such call") : "session-1") } });
  await cc.start("m1", "Go.");
  await cc.step("m1", 0, cost(1, 0, 0, 0, 1), { during: () => cc.spawn("a1", "Look.") });
  await cc.step("t1", 0, { get input_tokens() { throw new Error("a fault"); } }, { agent: "a1" });
  await cc.end("t1", "Seen.", { agent: "a1" });
  await drain(state);
  assert.deepEqual(posts(state).at(-1).agents.map((a) => a.id), ["main", "a1"]);
  assert.deepEqual(said(state), [], "a turn whose conversation is not known waits");
});

test("the record holds a thousand turns and a thousand loops, lets the oldest that ended go first, and keeps no text", () => {
  const work = new Work(), t = 1;
  const turn = (id, agent) => {
    work.take({ ev: "start", t, turn: id, agent, text: "a brief of some words" });
    work.take({ ev: "conversation", turn: id, id: "c1" });
    work.take({ ev: "step", t, turn: id, agent, index: 0 });
    work.take({ ev: "answer", t, turn: id, model: "claude-opus-5-6", effort: null, usage: cost(1, 0, 0, 0, 1) });
  };
  turn("main-runs", "main");
  for (let i = 0; i < KEPT + 5; i++) {
    turn(`t${i}`, `a${i}`);
    work.take({ ev: "end", t, turn: `t${i}`, reason: "answer", answerChars: 4 });
  }
  work.take({ ev: "list", t: 2, agents: [] });
  const held = [];
  for (let owed = work.owed(); owed.turns.length > 0; owed = work.owed()) {
    held.push(...owed.turns.map((o) => o.said.turn));
    work.took(owed.turns);
  }
  // 1,006 turns began. The main loop's still runs, so the six oldest that ended have gone: t0 to t5.
  assert.deepEqual([held.length, held[0], held[1], held.at(-1)], [KEPT, "main-runs", "t6", `t${KEPT + 4}`]);
  assert.deepEqual([work.begun("main"), work.begun("a5"), work.begun("a6")], [1, null, 1], "the main loop's count stays");
  assert.ok(!inspect(work, { depth: null, maxArrayLength: null }).includes("some words"));
});
