// The plugin gives Claude two tools, `usage` and `room`, adds one fixed sentence at the end of the Agent
// tool's description, gives the person `/deck`, which plugin-deck.test.mjs holds, and watches each agent of the
// session for the Room. The rule loads the mod with a hand-made `on` and `$`, so it runs with no Claude Code
// binary. The `$` it hands out holds the calls the mod may make, and any other call, a file written or a request
// that is not to the app's socket, fails it. It hooks only events every build in use knows, and puts no
// `tool.call` hook on a tool of Claude Code's: such a hook turns off the tool's move to the background and its
// live output.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { VERSION } from "../plugin/mod/register.ts";
import { SENTENCE, TOOL, ROOM_TOOL } from "../plugin/mod/tools.ts";
import { MISSING, DANGLING, LINK, QOTA, hooks, hook, mac, answer, settle, elapse, begin, spawn, refused, clock } from "./plugin-harness.mjs";

// Every event the mod hooks is known to Claude Code 2.1.332, the oldest build in use: one hook on an event a
// build does not know takes the whole plugin away on that build, the usage tool with it, and says nothing.
// `claude plugin validate`, run with that build, is the authority: it refuses session.state, session.load
// and ui.key there. The public types file at the tag v2.1.332 names events the binary refuses.
// It takes state.set with the engine's focus as its matcher. A session of 2.1.332 holds no value there and raises
// no change of it, so the mod posts no focus on that build, as `tools/standin six --interactive --focus` shows.
const KNOWN_ON_OLDEST = new Set(["session.start", "session.end", "agent.spawn", "agent.report", "turn.start", "turn.step",
  "turn.complete", "tool.call", "tool.describe", "session.measure", "session.receive", "session.compact", "state.set", "command.run"]);

test("the module's hooks: its two tools, its command, Agent's description, the Room's watch on every agent, and the pane's focus", () => {
  const shape = hooks.map((h) => `${h.event} ${JSON.stringify(h.matcher ?? null)}`);
  assert.deepEqual(shape, [
    "session.start null",
    "session.measure null",
    `state.set ${JSON.stringify({ plugin: "engine", key: "focus" })}`,
    `tool.call ${JSON.stringify({ tool: TOOL })}`,
    `tool.call ${JSON.stringify({ tool: ROOM_TOOL })}`,
    `command.run ${JSON.stringify({ command: "deck" })}`,
    `tool.describe ${JSON.stringify({ tool: "Agent" })}`,
    "agent.spawn null",
    "turn.start null",
    "turn.step null",
    "turn.complete null",
    "agent.report null",
    "session.receive null",
    "session.compact null",
    "session.end null",
  ]);
  for (const h of hooks) assert.ok(KNOWN_ON_OLDEST.has(h.event), `${h.event} is not known to Claude Code 2.1.332.`);
});

test("the plugin's files name that one module, the name qotafolio and the version the posts carry", () => {
  const json = (p) => JSON.parse(readFileSync(new URL(`../plugin/${p}`, import.meta.url), "utf8"));
  assert.deepEqual(json("hooks/hooks.json").modules, ["../mod/register.ts"]);
  assert.equal(json(".claude-plugin/plugin.json").name, "qotafolio");
  assert.equal(json(".claude-plugin/plugin.json").version, VERSION);
});

// The input of `usage` without its words: a launch, as Kit's `FanOut` reads it, kit/engine/fit/FanOut.swift.
const LAUNCH = {
  type: "object",
  properties: {
    agents: {
      type: "array",
      items: {
        type: "object",
        properties: {
          count: { type: "integer", minimum: 1 },
          model: { type: "string", enum: ["fable", "opus", "sonnet", "haiku"] },
          effort: { type: "string", enum: ["low", "medium", "high", "xhigh", "max"] },
          minutes: { type: "integer", minimum: 1 },
        },
        required: ["count", "model", "effort"],
      },
    },
  },
};
const wordless = (schema) => JSON.parse(JSON.stringify(schema, (key, value) => (key === "description" ? undefined : value)));

test("the tools are registered once each: usage with one optional launch of agents, room with one optional agent", async () => {
  const state = mac({ run: async () => assert.fail("only qota socket runs at the session's start") });
  await hooks[0].hook(state.$, { cwd: "/work" }, async (e) => e);
  assert.deepEqual(state.calls.registered.map((t) => t.name), ["usage", "room"]);
  const [usage, room] = state.calls.registered;
  assert.deepEqual(wordless(usage.inputSchema), LAUNCH);
  const { agents } = usage.inputSchema.properties;
  for (const [name, field] of Object.entries({ agents, ...agents.items.properties })) assert.ok(field.description, `usage says nothing of ${name}.`);
  assert.deepEqual(Object.keys(room.inputSchema.properties), ["agent"]);
  assert.equal(room.inputSchema.required, undefined);
});

test("the tool's answer is qota's output byte for byte, from the app the link leads to, with a four second wait", async () => {
  const text = "A  week 42% used\n  resets Fri 13:00\n\n   é trailing   \n\n";
  const state = mac({ run: async () => ({ exitCode: 0, stdout: text, stderr: "noise\n" }) });
  assert.deepEqual(await answer(state), { result: text });
  assert.deepEqual(state.calls.run, [{ argv: [QOTA, "usage"], init: { timeoutMs: 4000, env: {} } }]);
});

for (const [what, real] of [["a missing link", MISSING], ["a dangling link", DANGLING]]) {
  test(`${what} says QotaFolio is not installed, and runs nothing`, async () => {
    const state = mac({ real, run: async () => assert.fail(`${what} runs nothing`) });
    assert.deepEqual(await answer(state), {
      result: "QotaFolio is not installed, or it has not been opened since it was installed. Open QotaFolio once, then ask again.",
    });
  });
}

// What Claude Code 2.1.334 says of a stat that fails, by the errno, and of one it refuses. Only a path with nothing at it
// is an app that is not installed.
test("a link that cannot be read says that the plugin could not look, and why, and not that QotaFolio is not installed", async () => {
  const could = (why) => ({ result: `The plugin could not look for QotaFolio, so the usage cannot be read: ${why}. Wait a moment, then ask again.` });
  const gone = { result: "QotaFolio is not installed, or it has not been opened since it was installed. Open QotaFolio once, then ask again." };
  for (const [message, said] of [
    [`qotafolio: $.fs.stat(${LINK}) failed: EACCES`, could("~/.local/bin/qota could not be read (EACCES)")],
    [`qotafolio: $.fs.stat: ${LINK} refused: a network location is not reached from here`, could("~/.local/bin/qota could not be read (a network location is not reached from here)")],
    [`qotafolio: $.fs.stat(${LINK}) failed: ENOTDIR`, gone],
  ]) {
    const state = mac({ run: async () => assert.fail("nothing runs") });
    state.$.fs.stat = refused(message);
    assert.deepEqual(await answer(state), said, message);
  }
  for (const [read, why] of [[async () => undefined, "HOME is not set"], [refused("qotafolio: $.env.get(HOME) failed: the session has ended"), "HOME could not be read (the session has ended)"]]) {
    const state = mac({ run: async () => assert.fail("nothing runs") });
    state.$.env.get = read;
    assert.deepEqual(await answer(state), could(why));
  }
});

for (const real of [LINK, "/opt/homebrew/bin/qota", "/Applications/Other.app/Contents/MacOS/other", "/Users/someone/QotaFolio.app/qota"]) {
  test(`a qota that is not in an app's bundle, ${real}, is not run, and the tool says it is not QotaFolio's`, async () => {
    const state = mac({ real, run: async () => assert.fail(`${real} is not QotaFolio's, and is not run`) });
    assert.deepEqual(await answer(state), {
      result: "~/.local/bin/qota is not QotaFolio's command, so the usage cannot be read.",
    });
  });
}

test("a qota that fails says its first line on stderr", async () => {
  const state = mac({ run: async () => ({ exitCode: 3, stdout: "ignored", stderr: "the store cannot be read\nmore\n" }) });
  assert.deepEqual(await answer(state), { result: "QotaFolio could not read the usage: the store cannot be read" });
});

test("a qota that fails with nothing on stderr says its exit code", async () => {
  const state = mac({ run: async () => ({ exitCode: 3, stdout: "ignored", stderr: "" }) });
  assert.deepEqual(await answer(state), { result: "QotaFolio could not read the usage: qota ended with exit code 3." });
});

test("a qota that does not answer in four seconds says so", async () => {
  const state = mac({
    run: async () => Promise.reject(Object.assign(new Error("qotafolio: $.process.run(/x/qota) aborted: still running after 4000ms"), { name: "HooksError" })),
  });
  assert.deepEqual(await answer(state), { result: "QotaFolio did not answer within 4 seconds." });
});

test("a qota that cannot be started says why, in one line, and not that it was slow", async () => {
  const state = mac({
    run: async () => Promise.reject(new Error("qotafolio: $.process.run(/x/qota) failed to start: EACCES: permission denied, posix_spawn '/x/qota'")),
  });
  assert.deepEqual(await answer(state), {
    result: "QotaFolio could not read the usage: EACCES: permission denied, posix_spawn '/x/qota'",
  });
});

test("Agent's description ends with the sentence, after whatever was there", async () => {
  const describe = hooks.find((h) => h.event === "tool.describe").hook;
  const out = await describe({}, { tool: "Agent" }, async (e) => ({ description: "Launch a new agent.", isDeferred: true }));
  assert.deepEqual(out, { description: `Launch a new agent.\n\n${SENTENCE}`, isDeferred: true });
  const bare = await describe({}, { tool: "Agent" }, async () => ({ isDeferred: true }));
  assert.deepEqual(bare, { description: SENTENCE, isDeferred: true });
  assert.equal(
    SENTENCE,
    "Before a large launch, a workflow or about ten agents or more, pass its plan to the `usage` tool, each group's count, model and effort: it projects the share of each Claude account's week the plan takes, from this person's own record of work.",
  );
});


test("with no QotaFolio, the session runs as if the mod were not there: nothing is posted", async () => {
  const state = mac({ real: MISSING, run: async () => assert.fail("nothing runs") });
  await begin(state);
  for (const id of ["a1", "a2"]) await spawn(state, id);
  await settle();
  assert.deepEqual([state.calls.fetch.length, state.calls.timers.length, state.calls.run.length], [0, 0, 0]);
});

test("a start that fails ends the posting: the session goes on, a timer that fires posts nothing, and nothing loops", async () => {
  const state = mac({
    run: async () => assert.fail("no usage asked"),
    fetch: async () => ({ status: 200, text: "{}" }),
    session: { version: async () => Promise.reject(new Error("$.session.version is not on this build")) },
  });
  await begin(state);
  assert.ok(await spawn(state, "a1"), "the session goes on");
  await settle();
  for (const fire of state.calls.timers.splice(0)) fire();
  await settle();
  assert.equal(state.calls.fetch.length, 0);
});

test("the room tool posts the Room first, then answers with the app's text, for the whole room or one agent, with a three second wait", async () => {
  const state = mac({ run: async () => assert.fail("no usage asked"), fetch: async (url) => (url.includes("/v1/room") ? { status: 200, text: "room · 2 agents\n" } : { status: 200, text: '{"want":[]}' }) });
  await begin(state);
  const room = hook("tool.call", ROOM_TOOL);
  assert.deepEqual(await room(state.$, {}, null), { result: "room · 2 agents\n" });
  assert.deepEqual(await room(state.$, { agent: "fan quick leaf" }, null), { result: "room · 2 agents\n" });
  // The start's post, then a post before each question, so that the hub answers with the Room as it is now.
  assert.deepEqual(state.calls.fetch.map((f) => [f.url, f.init.timeoutMs]), [
    ["http://qotafolio/v2/session", 300],
    ["http://qotafolio/v2/session", 300],
    ["http://qotafolio/v1/room", 3000],
    ["http://qotafolio/v2/session", 300],
    ["http://qotafolio/v1/room?agent=fan%20quick%20leaf", 3000],
  ]);
});

for (const [what, fetch, said] of [
  ["no socket file", refused("q: $.http.fetch(http://qotafolio/v1/room) over hub.sock failed: ENOENT: ENOENT: Was there a typo?"), "QotaFolio is not running, so the room cannot be read. Open QotaFolio, then ask again."],
  ["a socket nobody listens at", refused("q: $.http.fetch(http://qotafolio/v1/room) over hub.sock failed: ECONNREFUSED: ECONNREFUSED"), "QotaFolio is not running, so the room cannot be read. Open QotaFolio, then ask again."],
  ["an app that does not answer", refused("q: $.http.fetch(http://qotafolio/v1/room) over hub.sock aborted: no complete answer within 3000ms"), "QotaFolio did not answer within 3 seconds."],
]) {
  test(`the room tool says so when there is ${what}`, async () => {
    const state = mac({ run: async () => assert.fail("no usage asked"), fetch });
    await begin(state);
    assert.deepEqual(await hook("tool.call", ROOM_TOOL)(state.$, {}, null), { result: said });
  });
}

test("on Claude Code 2.1.332, which ignores a request's timeout, the room tool answers after its three seconds and not that build's thirty", async () => {
  const state = mac({ run: async () => assert.fail("no usage asked"), fetch: (url) => (url.includes("/v1/room") ? new Promise(() => {}) : Promise.resolve({ status: 200, text: '{"want":[]}' })) });
  await begin(state);
  const answered = hook("tool.call", ROOM_TOOL)(state.$, {}, null);
  await settle();
  assert.deepEqual(state.calls.timers.filter((t) => !t.cancelled).map((t) => t.ms), [3000]);
  await elapse(state);
  assert.deepEqual(await answered, { result: "QotaFolio did not answer within 3 seconds." });
});

test("the room tool says QotaFolio is not installed when the link leads nowhere", async () => {
  const state = mac({ real: MISSING, run: async () => assert.fail("nothing runs") });
  await begin(state);
  assert.deepEqual(await hook("tool.call", ROOM_TOOL)(state.$, {}, null), {
    result: "QotaFolio is not installed, or it has not been opened since it was installed. Open QotaFolio once, then ask again.",
  });
});

test("a session that began before QotaFolio was opened finds it at the next room call, posts itself, then answers from the hub", async () => {
  const state = mac({
    real: MISSING,
    run: async () => assert.fail("no usage asked"),
    fetch: async (url) => (url.includes("/v1/room") ? { status: 200, text: "room · 1 agent\n" } : { status: 200, text: '{"want":[]}' }),
  });
  await begin(state);
  const room = hook("tool.call", ROOM_TOOL);
  assert.deepEqual(await room(state.$, {}, null), {
    result: "QotaFolio is not installed, or it has not been opened since it was installed. Open QotaFolio once, then ask again.",
  });
  state.link.real = QOTA;
  assert.deepEqual(await room(state.$, {}, null), { result: "room · 1 agent\n" });
  // The session posts before the question, so that the hub answers with this session's room.
  assert.deepEqual(state.calls.fetch.map((f) => f.url), ["http://qotafolio/v2/session", "http://qotafolio/v1/room"]);
});

test("a session with no QotaFolio asks for the socket again at a change thirty seconds after it last asked, and posts once it is there", async () => {
  const state = mac({ real: MISSING, run: async () => assert.fail("no usage asked"), fetch: async () => ({ status: 200, text: '{"want":[]}' }) });
  await begin(state);
  state.link.real = QOTA;
  await spawn(state, "a1");
  await settle();
  assert.deepEqual([state.calls.fetch.length, state.calls.run.length], [0, 0], "within the thirty seconds, nothing is asked");
  clock.offset += 30_000;
  await spawn(state, "a2");
  await settle();
  assert.deepEqual(state.calls.run.map((r) => r.argv[1]), ["socket"]);
  assert.deepEqual(state.calls.fetch.map((f) => f.body.agents.map((a) => a.id)), [["main", "a1", "a2"]]);
});
