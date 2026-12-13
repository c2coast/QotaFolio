// The mod learns its session's limits from each answer, keeps the last list that was not empty, posts the list when it
// changes, and hands the week to `qota usage` in the environment. It runs on the harness of plugin.test.mjs.
import assert from "node:assert/strict";
import { test } from "node:test";
import { QOTA, hook, mac, answer, settle, begin, spawn } from "./plugin-harness.mjs";

// The limits as Claude Code gives them at session.measure: its kinds and its ISO times, and a percent the mod drops.
const WEEK = "2026-12-13T10:00:00.000Z";
const FIVE = "2026-12-10T15:00:00.000Z";
const rate = (week, five = FIVE) => [
  { kind: "five_hour", percentUsed: 50, resetsAt: five },
  { kind: "seven_day", percentUsed: 21, resetsAt: week },
];
const measure = (state, rateLimits) => hook("session.measure")(state.$, { changed: ["rateLimits"], rateLimits }, async (e) => e);
const flush = async (state) => {
  for (let i = 0; i < 5; i++) {
    await settle();
    for (const fire of state.calls.timers.splice(0)) fire();
  }
  await settle();
};
const limitsOf = (state) => state.calls.fetch.map((f) => f.body.session.limits);

test("a measure with the limits is posted at once, and the usage tool then runs qota with the week in its environment", async () => {
  const state = mac({ run: async () => ({ exitCode: 0, stdout: "ok", stderr: "" }), fetch: async () => ({ status: 200, text: '{"want":[]}' }) });
  await begin(state);
  await answer(state);
  assert.deepEqual(state.calls.run.at(-1).init.env, {}, "no limits known yet: no variable");
  await measure(state, rate(WEEK));
  await flush(state);
  const last = state.calls.fetch.at(-1).body;
  assert.deepEqual(last.agents.map((a) => a.id), ["main"]);
  assert.deepEqual(last.session.limits, [{ kind: "five_hour", resetsAt: FIVE }, { kind: "seven_day", resetsAt: WEEK }]);
  assert.ok(limitsOf(state).slice(0, -1).every((l) => l === undefined), "until then the field is absent");
  await answer(state);
  assert.deepEqual(state.calls.run.at(-1), { argv: [QOTA, "usage"], init: { timeoutMs: 4000, env: { QOTA_SESSION_WEEK: WEEK } } });
});

test("an empty list keeps the last one, and the same list is not posted again", async () => {
  const state = mac({ run: async () => ({ exitCode: 0, stdout: "ok", stderr: "" }), fetch: async () => ({ status: 200, text: '{"want":[]}' }) });
  await begin(state);
  await measure(state, rate(WEEK));
  await flush(state);
  const posts = state.calls.fetch.length;
  await measure(state, []);
  await measure(state, undefined);
  await measure(state, rate(WEEK));
  await flush(state);
  assert.equal(state.calls.fetch.length, posts, "nothing changed, so nothing is posted");
  await answer(state);
  assert.equal(state.calls.run.at(-1).init.env.QOTA_SESSION_WEEK, WEEK, "the last list stays known");
  await spawn(state, "a1");
  await flush(state);
  assert.equal(state.calls.fetch.at(-1).body.session.limits[1].resetsAt, WEEK, "every post carries the kept list");
});

test("a reset time that moves alone is posted, and a list with no seven_day window sets no variable", async () => {
  const state = mac({ run: async () => ({ exitCode: 0, stdout: "ok", stderr: "" }), fetch: async () => ({ status: 200, text: '{"want":[]}' }) });
  await begin(state);
  await measure(state, rate(WEEK));
  await flush(state);
  const moved = "2026-12-14T10:00:00.000Z";
  await measure(state, rate(moved));
  await flush(state);
  assert.equal(state.calls.fetch.at(-1).body.session.limits[1].resetsAt, moved);
  await measure(state, [{ kind: "five_hour", percentUsed: 1, resetsAt: FIVE }]);
  await flush(state);
  await answer(state);
  assert.deepEqual(state.calls.run.at(-1).init.env, {}, "a list with no week gives no week");
});

test("the start asks for the session's usage once for the window and the limits, and each post asks again for the cost", async () => {
  let asked = 0;
  const state = mac({
    run: async () => assert.fail("no usage asked"),
    fetch: async () => ({ status: 200, text: '{"want":[]}' }),
    session: { usage: async () => (asked++, { context: { window: 1000000 }, rateLimits: rate(WEEK) }) },
  });
  await begin(state);
  // One call at the start reads both the window and the limits, and the first post reads usage once more, for its cost.
  assert.equal(asked, 2, "the start's one call, and the first post's");
  const first = state.calls.fetch[0].body;
  assert.deepEqual(first.session.limits, [{ kind: "five_hour", resetsAt: FIVE }, { kind: "seven_day", resetsAt: WEEK }]);
  assert.equal(first.session.id, "session-1");
  await spawn(state, "a1");
  await flush(state);
  assert.equal(asked, 1 + state.calls.fetch.length, "after the start, one read of usage for each post and no more");
  assert.deepEqual(state.calls.fetch.at(-1).body.session.limits, first.session.limits, "the same limits as the start's: the post's read of usage says them too");
});

test("a first turn's agent spends before any measure: the post that says the cost says the week from the same read", async () => {
  // A new session knows no week until its first answer, and session.measure comes only at the turn's end. Here the
  // start's read says no cost and no limits; then the first answer comes back, with $0.25 and the limits, and the main
  // loop launches an agent before the turn ends. Worked out by hand: that agent's post says cost 0.25 and the week.
  let answered = false;
  const state = mac({
    run: async () => ({ exitCode: 0, stdout: "ok", stderr: "" }),
    fetch: async () => ({ status: 200, text: '{"want":[]}' }),
    session: { usage: async () => (answered ? { cost: { usd: 0.25 }, rateLimits: rate(WEEK) } : { cost: { usd: 0 }, rateLimits: [] }) },
  });
  await begin(state);
  await flush(state);
  assert.equal(state.calls.fetch.at(-1).body.session.limits, undefined, "no answer yet: no limits");
  answered = true;
  await spawn(state, "a1");
  await flush(state);
  const post = state.calls.fetch.at(-1).body.session;
  assert.equal(post.cost, 0.25);
  assert.deepEqual(post.limits, [{ kind: "five_hour", resetsAt: FIVE }, { kind: "seven_day", resetsAt: WEEK }]);
  await answer(state);
  assert.equal(state.calls.run.at(-1).init.env.QOTA_SESSION_WEEK, WEEK, "the usage tool has the week the post learned");
});

test("a usage that throws at once leaves the session's start whole", async () => {
  const state = mac({
    run: async () => ({ exitCode: 0, stdout: "ok", stderr: "" }),
    session: { usage: () => { throw new Error("no usage in this build") } },
  });
  await begin(state);
  assert.deepEqual(state.calls.registered.map((t) => t.name), ["usage", "room"]);
});

test("a reset is sent as Claude Code's time written in UTC, and a limit whose reset is not a time is dropped while the others go", async () => {
  const state = mac({ run: async () => ({ exitCode: 0, stdout: "ok", stderr: "" }), fetch: async () => ({ status: 200, text: '{"want":[]}' }) });
  await begin(state);
  await measure(state, [
    { kind: "seven_day", percentUsed: 1, resetsAt: "2026-12-13T10:00:00+00:00" },
    { kind: "five_hour", percentUsed: 1, resetsAt: "soon" },
    { kind: "seven_day_opus", percentUsed: 1, resetsAt: "1969-12-31T23:59:59.000Z" },
    { kind: "seven_day_sonnet", percentUsed: 1, resetsAt: "2100-01-01T00:00:01.000Z" },
  ]);
  await flush(state);
  assert.deepEqual(state.calls.fetch.at(-1).body.session.limits, [{ kind: "seven_day", resetsAt: "2026-12-13T10:00:00.000Z" }]);
});
