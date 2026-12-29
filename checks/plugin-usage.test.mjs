// The `usage` tool with a launch: the mod hands each group to `qota usage` as words after the verb, and checks nothing
// itself. Kit's `FanOut` is the one parser, kit/engine/fit/FanOut.swift, whose head says the grammar, so what `qota`
// says of a word it cannot read reaches Claude as any failure does. It runs on the harness of plugin.test.mjs.
import assert from "node:assert/strict";
import { test } from "node:test";
import { TOOL } from "../plugin/mod/register.ts";
import { QOTA, hook, mac, begin, settle } from "./plugin-harness.mjs";

const ran = async () => ({ exitCode: 0, stdout: "ok", stderr: "" });
/** The tool called with `input`, as Claude Code spreads a call's input on the event. */
const call = (state, input) => hook("tool.call", TOOL)(state.$, { tool: TOOL, ...input }, null);
/** The words after `usage` in the one `qota` run that a call with `input` made. */
async function wordsOf(input) {
  const state = mac({ run: ran });
  assert.deepEqual(await call(state, input), { result: "ok" });
  assert.equal(state.calls.run.length, 1);
  const [{ argv, init }] = state.calls.run;
  assert.deepEqual([argv.slice(0, 2), init], [[QOTA, "usage"], { timeoutMs: 4000, env: {} }]);
  return argv.slice(2);
}

const opus = { count: 6, model: "opus", effort: "high", minutes: 60 };
const sonnet = { count: 4, model: "sonnet", effort: "medium" };

test("one group is its count, model, effort and minutes, a word each", async () => {
  assert.deepEqual(await wordsOf({ agents: [opus] }), ["6", "opus", "high", "60"]);
});

test("groups follow each other, and a group with no minutes is three words", async () => {
  assert.deepEqual(await wordsOf({ agents: [opus, sonnet] }), ["6", "opus", "high", "60", "4", "sonnet", "medium"]);
  assert.deepEqual(await wordsOf({ agents: [sonnet, { ...opus, minutes: null }] }), ["4", "sonnet", "medium", "6", "opus", "high"]);
});

test("no list and an empty one run `qota usage` with no word more", async () => {
  for (const input of [{}, { agents: null }, { agents: [] }]) assert.deepEqual(await wordsOf(input), [], JSON.stringify(input));
});

test("a value that is no list, or no group, becomes a word, so that qota says what is wrong with it", async () => {
  assert.deepEqual(await wordsOf({ agents: "six opus agents" }), ["six opus agents"]);
  assert.deepEqual(await wordsOf({ agents: 6 }), ["6"]);
  assert.deepEqual(await wordsOf({ agents: { count: 6 } }), ['{"count":6}']);
  assert.deepEqual(await wordsOf({ agents: ["6 opus high", null] }), ["6 opus high", "missing"]);
});

test("a field a group does not give keeps its place as a word, so that no other word is read in it", async () => {
  // Left out, the count's place would let these words read as 6 opus high, then 4 sonnet medium.
  const agents = [{ ...opus, minutes: 4 }, { model: "sonnet", effort: "medium" }];
  assert.deepEqual(await wordsOf({ agents }), ["6", "opus", "high", "4", "missing", "sonnet", "medium"]);
  assert.deepEqual(await wordsOf({ agents: [{ count: 6, model: "", effort: " ", minutes: 1.5 }] }), ["6", "missing", "missing", "1.5"]);
});

test("qota's refusal of a word reaches Claude as its first line", async () => {
  const line = 'qota: "extreme" is not an effort. A group of agents is a count, a model, an effort and, when a length is known, its minutes.';
  const state = mac({ run: async () => ({ exitCode: 64, stdout: "", stderr: `${line}\nmore\n` }) });
  assert.deepEqual(await call(state, { agents: [{ ...sonnet, effort: "extreme" }] }), { result: `QotaFolio could not read the usage: ${line}` });
  assert.deepEqual(state.calls.run[0].argv, [QOTA, "usage", "4", "sonnet", "extreme"]);
});

// It is last: the session it begins keeps its week.
test("a launch goes with the session's week in the environment", async () => {
  const week = "2026-12-13T10:00:00.000Z";
  const state = mac({ run: ran, fetch: async () => ({ status: 200, text: '{"want":[]}' }) });
  await begin(state);
  await hook("session.measure")(state.$, { rateLimits: [{ kind: "seven_day", percentUsed: 21, resetsAt: week }] }, async (e) => e);
  await settle();
  await call(state, { agents: [sonnet] });
  assert.deepEqual(state.calls.run.at(-1), { argv: [QOTA, "usage", "4", "sonnet", "medium"], init: { timeoutMs: 4000, env: { QOTA_SESSION_WEEK: week } } });
});
