// The plugin gives Claude two tools, `usage` and `room`, adds one fixed sentence at the end of the Agent
// tool's description, and watches each agent of the session for the Room. The rule loads the mod with a
// hand-made `on` and `$`, so it runs with no Claude Code binary. The `$` it hands out holds the calls the
// mod may make, and any other call, a file written or a request that is not to the app's socket, fails it.
// It hooks only events every build in use knows, and puts no `tool.call` hook on a tool of Claude Code's:
// such a hook turns off the tool's move to the background and its live output.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { register, SENTENCE, TOOL, ROOM_TOOL, VERSION } from "../plugin/mod/register.ts";

const MOD = "plugin/mod/register.ts";
const HOME = "/Users/someone";
const LINK = `${HOME}/.local/bin/qota`;
const QOTA = "/Applications/QotaFolio.app/Contents/MacOS/qota";

const hooks = [];
register((event, matcher, hook) => {
  if (typeof matcher === "function") hook = matcher, matcher = undefined;
  hooks.push({ event, matcher, hook });
  return { catch() {} };
});

// What `$.fs.stat(LINK, { resolve: true })` answers on Claude Code 2.1.334: a missing path rejects with
// ENOENT last, and a dangling link is the link's own stat with no realPath.
const MISSING = Symbol("missing");
const DANGLING = Symbol("dangling");
const stat = (real) =>
  real === MISSING
    ? Promise.reject(new Error(`qotafolio: $.fs.stat(${LINK}) failed: ENOENT`))
    : Promise.resolve({ kind: "file", size: 1, mtimeMs: 1, isLink: true, ...(real === DANGLING ? {} : { realPath: real }) });

// The mod reads Date.now(); a timer the test runs moves it on by the timer's wait. A mod that posts in a
// loop with no wait never lets a timer of the test run, so the clock stops it at its fuse with an error.
const clock = { offset: 0, reads: 0, fuse: Infinity };
const now = Date.now;
Date.now = () => {
  if (++clock.reads > clock.fuse) throw new Error("the mod posts in a loop that never waits");
  return now() + clock.offset;
};

export const SOCKET = "/Users/someone/Library/Application Support/net.c2coast.QotaFolio/hub.sock";

// The Mac as the mod sees it. `run` answers `qota usage`; `qota socket` prints SOCKET. `fetch` answers the
// app's socket; by default it never answers, as a paused app.
function mac({ real = QOTA, run, fetch = () => new Promise(() => {}), session = {} }) {
  const calls = { run: [], registered: [], fetch: [], timers: [] };
  const link = { real }; // where ~/.local/bin/qota leads: a test may change it, as opening QotaFolio does
  const allowed = {
    tool: { register: async (tool) => void calls.registered.push(tool) },
    env: { get: async (name) => (name === "HOME" ? HOME : assert.fail(`${MOD} read the variable ${name}.`)) },
    fs: {
      stat: async (path, options) =>
        path === LINK && options?.resolve === true ? stat(link.real) : assert.fail(`${MOD} asked for ${path} ${JSON.stringify(options)}, not ${LINK} resolved.`),
    },
    process: {
      run: async (argv, init) => {
        calls.run.push({ argv, init });
        return argv[1] === "socket" ? { exitCode: 0, stdout: `${SOCKET}\n`, stderr: "" } : run();
      },
    },
    http: {
      fetch: async (url, init) => {
        assert.equal(init?.socketPath, SOCKET, `${MOD} sent a request that is not to the app's socket: ${url}`);
        assert.ok(init.timeoutMs > 0 && init.timeoutMs <= 3000, `${MOD} sent a request with no short timeout: ${url}`);
        calls.fetch.push({ url, init, body: init.body ? JSON.parse(init.body) : undefined });
        return fetch(url, init);
      },
    },
    session: {
      id: async () => "session-1",
      version: async () => ({ version: "2.1.334" }),
      usage: async () => ({ context: { window: 1000000 } }),
      messages: async () => [],
      ...session,
    },
    agent: { list: async () => [] },
    clock: { after: (ms, fn) => (calls.timers.push(() => ((clock.offset += ms), fn())), { cancel() {} }) },
  };
  const $ = new Proxy({}, {
    get: (_, noun) => allowed[noun] ?? assert.fail(`${MOD} reached $.${String(noun)}. The plugin holds no call but the ones it names.`),
  });
  return { $, calls, link };
}
const hook = (event, tool) => hooks.find((h) => h.event === event && (tool === undefined || h.matcher?.tool === tool)).hook;
const answer = async (state) => hook("tool.call", TOOL)(state.$, {}, null);

// Every event the mod hooks is known to Claude Code 2.1.332, the oldest build in use: one hook on an event a
// build does not know takes the whole plugin away on that build, the usage tool with it, and says nothing.
// `claude plugin validate`, run with that build, is the authority: it refuses session.state, session.load
// and ui.key there. The public types file at the tag v2.1.332 names events the binary refuses.
const KNOWN_ON_OLDEST = new Set(["session.start", "session.end", "agent.spawn", "agent.report", "turn.start", "turn.step",
  "turn.complete", "tool.call", "tool.describe", "session.measure", "session.receive", "session.compact"]);

test("the module's hooks: its two tools, Agent's description, and the Room's watch on every agent", () => {
  const shape = hooks.map((h) => `${h.event} ${JSON.stringify(h.matcher ?? null)}`);
  assert.deepEqual(shape, [
    "session.start null",
    `tool.call ${JSON.stringify({ tool: TOOL })}`,
    `tool.call ${JSON.stringify({ tool: ROOM_TOOL })}`,
    `tool.describe ${JSON.stringify({ tool: "Agent" })}`,
    "agent.spawn null",
    "turn.start null",
    "turn.step null",
    "turn.complete null",
    "agent.report null",
    "session.receive null",
    "session.compact null",
  ]);
  for (const h of hooks) assert.ok(KNOWN_ON_OLDEST.has(h.event), `${h.event} is not known to Claude Code 2.1.332.`);
});

test("the plugin's files name that one module, the name qotafolio and the version the posts carry", () => {
  const json = (p) => JSON.parse(readFileSync(new URL(`../plugin/${p}`, import.meta.url), "utf8"));
  assert.deepEqual(json("hooks/hooks.json").modules, ["../mod/register.ts"]);
  assert.equal(json(".claude-plugin/plugin.json").name, "qotafolio");
  assert.equal(json(".claude-plugin/plugin.json").version, VERSION);
});

test("the tools are registered once each: usage with no input, room with one optional agent", async () => {
  const state = mac({ run: async () => assert.fail("only qota socket runs at the session's start") });
  await hooks[0].hook(state.$, { cwd: "/work" }, async (e) => e);
  assert.deepEqual(state.calls.registered.map((t) => t.name), ["usage", "room"]);
  const [usage, room] = state.calls.registered;
  assert.deepEqual(usage.inputSchema, { type: "object", properties: {} });
  assert.deepEqual(Object.keys(room.inputSchema.properties), ["agent"]);
  assert.equal(room.inputSchema.required, undefined);
});

test("the tool's answer is qota's output byte for byte, from the app the link leads to, with a four second wait", async () => {
  const text = "A  week 42% used\n  resets Fri 13:00\n\n   é trailing   \n\n";
  const state = mac({ run: async () => ({ exitCode: 0, stdout: text, stderr: "noise\n" }) });
  assert.deepEqual(await answer(state), { result: text });
  assert.deepEqual(state.calls.run, [{ argv: [QOTA, "usage"], init: { timeoutMs: 4000 } }]);
});

for (const [what, real] of [["a missing link", MISSING], ["a dangling link", DANGLING]]) {
  test(`${what} says QotaFolio is not installed, and runs nothing`, async () => {
    const state = mac({ real, run: async () => assert.fail(`${what} runs nothing`) });
    assert.deepEqual(await answer(state), {
      result: "QotaFolio is not installed, or it has not been opened since it was installed. Open QotaFolio once, then ask again.",
    });
  });
}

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
    "Before you launch two or more agents, call the `usage` tool first. It shows how much each of the user's accounts has left, and a launch that does not fit stops at the limit.",
  );
});

const settle = async () => {
  for (let i = 0; i < 20; i++) await new Promise((r) => setImmediate(r));
};
const begin = async (state) => {
  await hook("session.start")(state.$, { cwd: "/work" }, async (e) => e);
  await settle();
};
const spawn = (state, agentId) =>
  hook("agent.spawn")(state.$, { description: `agent ${agentId}`, prompt: "Go.", tool_use_id: "toolu_1" }, async () => ({ agentId, model: "claude-haiku-5-5" }));
const refused = (message) => () => Promise.reject(Object.assign(new Error(message), { name: "HooksError" }));

test("the Room posts each change to the app's socket with a 300 ms wait, and one post at most is in flight", async () => {
  const state = mac({ run: async () => assert.fail("no usage asked") });
  await begin(state);
  for (const id of ["a1", "a2", "a3"]) await spawn(state, id);
  await settle();
  assert.equal(state.calls.fetch.length, 1, "a paused app holds one post, and the session goes on");
  const [{ url, init, body }] = state.calls.fetch;
  assert.deepEqual([url, init.method, init.timeoutMs], ["http://qotafolio/v1/session", "POST", 300]);
  assert.deepEqual(body.session, { id: "session-1", name: null, cwd: "/work", claudeCode: "2.1.334", plugin: VERSION, lead: null, member: null });
  assert.deepEqual(body.agents.map((a) => a.id), ["main"]);
});

test("a post that failed leaves its agents changed, and an app with no seat for the session hears everything again", async () => {
  const replies = [refused("$.http.fetch(...) over hub.sock failed: ENOENT: ENOENT"), async () => ({ status: 200, text: '{"seat":"new"}' }), async () => ({ status: 200, text: "{}" })];
  const state = mac({ run: async () => assert.fail("no usage asked"), fetch: () => replies.shift()() });
  await begin(state);
  await spawn(state, "a1");
  await settle();
  state.calls.timers.shift()();
  await settle();
  state.calls.timers.shift()();
  await settle();
  const sent = state.calls.fetch.map((f) => f.body.agents.map((a) => `${a.id}${a.lines ? ` ${a.lines.length} lines` : ""}`));
  // The first post fails. The second carries the main loop again, with the line that launched a1, and a1
  // with its brief. Its answer says the app held no seat, so the third carries both again, lines and all.
  assert.deepEqual(sent, [["main 0 lines"], ["main 1 lines", "a1 1 lines"], ["main 1 lines", "a1 1 lines"]]);
});

test("a statement that holds half an emoji is posted as a body that holds none", async () => {
  const state = mac({ run: async () => assert.fail("no usage asked"), fetch: async () => ({ status: 200, text: "{}" }) });
  await begin(state);
  // Half of 🤖, however it got into the text: Swift's JSONDecoder refuses the whole post for it.
  await hook("agent.spawn")(state.$, { description: "half \ud83e of one", prompt: "Go.", tool_use_id: "toolu_1" }, async () => ({ agentId: "a1", model: "claude-haiku-5-5" }));
  state.calls.timers.shift()();
  await settle();
  const raw = state.calls.fetch.map((f) => f.init.body).join("");
  assert.ok(state.calls.fetch.length >= 1 && raw.includes("half"), "the post went out");
  assert.ok(!/\\ud[89ab][0-9a-f]{2}(?!\\ud[c-f])/i.test(raw), `the body holds half an emoji as an escape: ${raw.slice(0, 300)}`);
  assert.ok(state.calls.fetch.some((f) => f.body.agents.some((a) => a.description === "half \ufffd of one")), "the half is replaced by the replacement character");
});

test("a post the app answers with 400 is not sent again: each agent goes out at its own next change", async () => {
  const replies = [async () => ({ status: 400, text: "Missing low code point in surrogate pair" }), async () => ({ status: 200, text: "{}" })];
  const state = mac({ run: async () => assert.fail("no usage asked"), fetch: () => replies.shift()() });
  await begin(state);
  await settle();
  assert.equal(state.calls.fetch.length, 1, "the first post went out and was refused");
  assert.equal(state.calls.timers.length, 0, "a refused post is not tried again after a second");
  await spawn(state, "a1");
  state.calls.timers.shift()();
  await settle();
  assert.deepEqual(state.calls.fetch.map((f) => f.body.agents.map((a) => a.id)), [["main"], ["main", "a1"]]);
  assert.equal(state.calls.timers.length, 0);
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
  clock.fuse = clock.reads + 10_000;
  try {
    await begin(state);
    assert.ok(await spawn(state, "a1"), "the session goes on");
    await settle();
    for (const fire of state.calls.timers.splice(0)) fire();
    await settle();
    assert.equal(state.calls.fetch.length, 0);
  } finally {
    clock.fuse = Infinity;
  }
});

test("a session started again, as after /clear, retires the Room it had: only the new session posts", async () => {
  let started = 0;
  const state = mac({
    run: async () => assert.fail("no usage asked"),
    fetch: async () => ({ status: 200, text: "{}" }),
    session: { id: async () => `session-${++started}` },
  });
  await begin(state);
  await spawn(state, "a1");
  await settle();
  assert.equal(state.calls.timers.length, 1, "a1 waits for the gap after the first post");
  const before = state.calls.fetch.length;
  await begin(state);
  for (let i = 0; i < 5 && state.calls.timers.length > 0; i++) {
    for (const fire of state.calls.timers.splice(0)) fire();
    await settle();
  }
  const after = state.calls.fetch.slice(before).map((f) => f.body.session.id);
  assert.deepEqual(after, ["session-2"]);
});

test("the room tool answers with the app's text, for the whole room or one agent, with a three second wait", async () => {
  const state = mac({ run: async () => assert.fail("no usage asked"), fetch: async (url) => (url.includes("/v1/room") ? { status: 200, text: "room · 2 agents\n" } : new Promise(() => {})) });
  await begin(state);
  const room = hook("tool.call", ROOM_TOOL);
  assert.deepEqual(await room(state.$, {}, null), { result: "room · 2 agents\n" });
  assert.deepEqual(await room(state.$, { agent: "fan quick leaf" }, null), { result: "room · 2 agents\n" });
  const asks = state.calls.fetch.filter((f) => f.url.includes("/v1/room"));
  assert.deepEqual(asks.map((f) => [f.url, f.init.timeoutMs]), [
    ["http://qotafolio/v1/room", 3000],
    ["http://qotafolio/v1/room?agent=fan%20quick%20leaf", 3000],
  ]);
});

for (const [what, fetch, said] of [
  ["no socket file", refused("q: $.http.fetch(http://qotafolio/v1/room) over hub.sock failed: ENOENT: ENOENT: Was there a typo?"), "QotaFolio is not running, so the room cannot be read. Open QotaFolio, then ask again."],
  ["a socket nobody listens at", refused("q: $.http.fetch(http://qotafolio/v1/room) over hub.sock failed: ECONNREFUSED: ECONNREFUSED"), "QotaFolio is not running, so the room cannot be read. Open QotaFolio, then ask again."],
  ["an app that does not answer", refused("q: $.http.fetch(http://qotafolio/v1/room) over hub.sock aborted: no complete answer within 3000ms"), "QotaFolio did not answer within 3 seconds."],
  ["an app that does not answer, on a build that ignores the timeout", refused("q: $.http.fetch(http://qotafolio/v1/room) over hub.sock aborted: no complete answer within 30000ms"), "QotaFolio did not answer within 30 seconds."],
]) {
  test(`the room tool says so when there is ${what}`, async () => {
    const state = mac({ run: async () => assert.fail("no usage asked"), fetch });
    await begin(state);
    assert.deepEqual(await hook("tool.call", ROOM_TOOL)(state.$, {}, null), { result: said });
  });
}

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
    fetch: async (url) => (url.includes("/v1/room") ? { status: 200, text: "room · 1 agent\n" } : { status: 200, text: '{"seat":"new"}' }),
  });
  await begin(state);
  const room = hook("tool.call", ROOM_TOOL);
  assert.deepEqual(await room(state.$, {}, null), {
    result: "QotaFolio is not installed, or it has not been opened since it was installed. Open QotaFolio once, then ask again.",
  });
  state.link.real = QOTA;
  assert.deepEqual(await room(state.$, {}, null), { result: "room · 1 agent\n" });
  // The session posts before the question, so that the hub answers with this session's room.
  assert.deepEqual(state.calls.fetch.map((f) => f.url), ["http://qotafolio/v1/session", "http://qotafolio/v1/room"]);
});

test("a session with no QotaFolio asks for the socket again at a change thirty seconds after it last asked, and posts once it is there", async () => {
  const state = mac({ real: MISSING, run: async () => assert.fail("no usage asked"), fetch: async () => ({ status: 200, text: "{}" }) });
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
