// The mod tells the app whether its session's terminal pane has the focus, as Claude Code tells the mod: the engine's
// state `focus`, read at the session's start and heard at each change through a state.set hook. It puts the focus
// in each post as `session.focus`, and leaves it out while Claude Code says `unknown` or nothing, as 2.1.332 does.
// It runs on the harness of plugin.test.mjs. Each expected value is worked out by hand from the changes a test makes.
import assert from "node:assert/strict";
import { test } from "node:test";
import { hook, mac, settle, begin, spawn } from "./plugin-harness.mjs";

const replied = async () => ({ status: 200, text: '{"want":[]}' });
const focus = (state, value, previous) =>
  hook("state.set")(state.$, { plugin: "engine", key: "focus", value, previous }, async (e) => e);
const flush = async (state) => {
  for (let i = 0; i < 5; i++) {
    await settle();
    for (const fire of state.calls.timers.splice(0)) fire();
  }
  await settle();
};
const said = (state) => state.calls.fetch.map((f) => [f.body.session.focus ?? "none", f.body.agents.map((a) => a.id).join(",")]);

test("a build that holds no focus posts none: every post leaves it out", async () => {
  const state = mac({ run: async () => assert.fail("no usage asked"), fetch: replied });
  await begin(state);
  await spawn(state, "a1");
  await flush(state);
  assert.ok(state.calls.fetch.length >= 1);
  assert.ok(state.calls.fetch.every((f) => !("focus" in f.body.session)), JSON.stringify(said(state)));
});

test("the focus read at the session's start goes in its first post, and it is the one state the mod reads", async () => {
  const state = mac({ run: async () => assert.fail("no usage asked"), fetch: replied, focus: async () => ({ value: "focused", version: 2 }) });
  await begin(state);
  await flush(state);
  assert.deepEqual(said(state), [["focused", "main"]]);
  assert.deepEqual(state.calls.state, [{ plugin: "engine", key: "focus" }]);
});

test("each change is posted, a post carries the newest focus, and unknown leaves it out", async () => {
  const state = mac({ run: async () => assert.fail("no usage asked"), fetch: replied });
  await begin(state);
  await flush(state);
  await focus(state, "focused", "unknown");
  await flush(state);
  await focus(state, "blurred", "focused");
  await flush(state);
  await focus(state, "blurred", "blurred"); // the same again: nothing to post
  await flush(state);
  await spawn(state, "a1");
  state.list[0].status = "idle"; // an agent at rest: no post goes each second for it
  await flush(state);
  await focus(state, "unknown", "blurred");
  await flush(state);
  assert.deepEqual(said(state), [
    ["none", "main"],
    ["focused", "main"],
    ["blurred", "main"],
    ["blurred", "main,a1"],
    ["none", "main,a1"],
  ]);
});

test("a change heard while the start reads the focus wins over what the read says", async () => {
  let answer;
  const state = mac({ run: async () => assert.fail("no usage asked"), fetch: replied, focus: () => new Promise((r) => (answer = r)) });
  const started = hook("session.start")(state.$, { cwd: "/work" }, async (e) => e);
  await settle();
  await focus(state, "blurred", "focused");
  answer({ value: "focused", version: 2 }); // read before the change landed
  await started;
  await flush(state);
  assert.deepEqual(said(state).map(([f]) => f), ["blurred"]);
});

test("a post that fails carries the focus again in the next", async () => {
  const replies = [replied, () => Promise.reject(new Error("$.http.fetch(...) over hub.sock failed: ENOENT: ENOENT")), replied];
  const state = mac({ run: async () => assert.fail("no usage asked"), fetch: () => replies.shift()() });
  await begin(state);
  await flush(state);
  await focus(state, "focused", "unknown");
  await flush(state);
  assert.deepEqual(said(state), [["none", "main"], ["focused", "main"], ["focused", "main"]]);
});
