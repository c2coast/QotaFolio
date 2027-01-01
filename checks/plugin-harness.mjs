// The harness of the plugin's rules: the mod loaded with a hand-made `on` and `$`, and the Mac as the mod sees it.
// Every plugin*.test.mjs runs on it.
import assert from "node:assert/strict";
import { register } from "../plugin/mod/register.ts";
import { TOOL } from "../plugin/mod/tools.ts";

export const MOD = "plugin/mod/register.ts";
export const HOME = "/Users/someone";
export const LINK = `${HOME}/.local/bin/qota`;
export const QOTA = "/Applications/QotaFolio.app/Contents/MacOS/qota";

export const hooks = [];
register((event, matcher, hook) => {
  if (typeof matcher === "function") hook = matcher, matcher = undefined;
  hooks.push({ event, matcher, hook });
  return { catch() {} };
});

// What `$.fs.stat(LINK, { resolve: true })` answers on Claude Code 2.1.334: a missing path rejects with
// ENOENT last, and a dangling link is the link's own stat with no realPath.
export const MISSING = Symbol("missing");
export const DANGLING = Symbol("dangling");
export const stat = (real) =>
  real === MISSING
    ? Promise.reject(new Error(`qotafolio: $.fs.stat(${LINK}) failed: ENOENT`))
    : Promise.resolve({ kind: "file", size: 1, mtimeMs: 1, isLink: true, ...(real === DANGLING ? {} : { realPath: real }) });

// The mod reads Date.now(), and here that clock stands still: only a timer the test runs moves it, by the timer's wait,
// or a test that adds to `offset`. The mod waits 100 ms between posts, so on the Mac's own clock a busy Mac that took
// that long between two steps of a test had the mod post at once, where the test means the wait. A mod that posts in
// a loop with no wait never lets a timer of the test run, so the clock stops it at its fuse with an error.
export const clock = { offset: 0, reads: 0, fuse: Infinity };
export const now = Date.now;
const started = now();
Date.now = () => {
  if (++clock.reads > clock.fuse) throw new Error("the mod posts in a loop that never waits");
  return started + clock.offset;
};

export const SOCKET = "/Users/someone/Library/Application Support/net.c2coast.QotaFolio/hub.sock";

// What `$.state.get` answers for the engine's focus: Claude Code 2.1.332 holds no such value, and answers so.
export const NO_FOCUS = { version: 0 };

// One entry of Claude Code's list, `$.agent.list()`, as Claude Code 2.1.341 gave it for a subagent the main loop
// launched in the background, before its first request came back: the fields the mod reads, and two it does not.
export const entry = (id, more = {}) => ({
  id, description: `agent ${id}`, type: "general-purpose", status: "running", kind: "local_agent", label: `agent ${id}`,
  startTime: 1_796_989_261_000, tokenCount: 0, hasRow: true, ...more,
});

// The Mac as the mod sees it. `run` answers `qota usage`; `qota socket` prints SOCKET. `fetch` answers the
// app's socket; by default it never answers, as a paused app. `focus` answers the read of the engine's focus.
// `list` is Claude Code's list of agents, which a test changes as Claude Code would: `spawn` adds an entry. `command`
// answers the registration of `/deck`, which Claude Code refuses when the person has a command of that name.
export function mac({ real = QOTA, run, fetch = () => new Promise(() => {}), session = {}, focus = async () => NO_FOCUS, list = [], command = async () => {} }) {
  clock.fuse = clock.reads + 10_000;
  const calls = { run: [], registered: [], commands: [], fetch: [], timers: [], state: [], lists: 0 };
  const link = { real }; // where ~/.local/bin/qota leads: a test may change it, as opening QotaFolio does
  const allowed = {
    tool: { register: async (tool) => void calls.registered.push(tool) },
    command: { register: async (spec) => (calls.commands.push(spec), command(spec)) },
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
    agent: { list: async () => (calls.lists++, structuredClone(list)) },
    state: {
      // The mod reads it with a catch, so a test asserts on `calls.state` too.
      get: async (ref) => {
        calls.state.push(ref);
        return ref?.plugin === "engine" && ref?.key === "focus" && Object.keys(ref).length === 2
          ? focus()
          : assert.fail(`${MOD} read the state ${JSON.stringify(ref)}. The plugin reads only the engine's focus.`);
      },
    },
    // A timer the test fires moves the clock on by its wait, `ms`. One the mod cancelled does nothing when fired.
    clock: {
      after: (ms, fn) => {
        const timer = Object.assign(() => timer.cancelled || ((clock.offset += ms), fn()), { ms, cancelled: false });
        calls.timers.push(timer);
        return { cancel: () => void (timer.cancelled = true) };
      },
    },
  };
  const $ = new Proxy({}, {
    get: (_, noun) => allowed[noun] ?? assert.fail(`${MOD} reached $.${String(noun)}. The plugin holds no call but the ones it names.`),
  });
  return { $, calls, link, list };
}
export const hook = (event, tool) => hooks.find((h) => h.event === event && (tool === undefined || h.matcher?.tool === tool)).hook;
export const answer = async (state) => hook("tool.call", TOOL)(state.$, {}, null);


export const settle = async () => {
  for (let i = 0; i < 20; i++) await new Promise((r) => setImmediate(r));
};
/** Lets the time of every timer pass, once each. */
export const elapse = async (state) => {
  await settle();
  for (const fire of state.calls.timers.splice(0)) fire();
  await settle();
};
export const begin = async (state) => {
  await hook("session.start")(state.$, { cwd: "/work" }, async (e) => e);
  await settle();
};
export const spawn = (state, agentId) =>
  hook("agent.spawn")(state.$, { description: `agent ${agentId}`, prompt: "Go.", tool_use_id: "toolu_1" }, async () => {
    state.list.push(entry(agentId));
    return { agentId, model: "claude-haiku-5-5" };
  });
export const refused = (message) => () => Promise.reject(Object.assign(new Error(message), { name: "HooksError" }));

let copies = 0;
/** One more copy of the mod, with a memory of its own, as Claude Code loads the plugin again: the hooks of its events. */
export async function load() {
  const { register } = await import(`../plugin/mod/register.ts?copy=${++copies}`);
  const own = new Map();
  register((event, matcher, hook) => (own.set(event, hook ?? matcher), { catch() {} }));
  return own;
}

/** What a request cost, as its stop says it: input, cache writes for five minutes and for an hour, cache reads, output. */
export const cost = (input, minutes, hour, read, output, more = {}) => ({
  input_tokens: input, output_tokens: output, cache_read_input_tokens: read, cache_creation_input_tokens: minutes + hour,
  ephemeral_5m_input_tokens: minutes, ephemeral_1h_input_tokens: hour, model: "claude-opus-5-6", ...more,
});

/** A Claude Code session on `state`, whose events reach the copies of the mod in `mods`, each as Claude Code raises it. */
export const claude = (state, ...mods) => {
  const raise = async (event, e, next = async (e) => e) => {
    const [mod] = mods; // the newest copy hears what is raised from now on
    return mod.get(event)(state.$, e, next);
  };
  const of = (agent) => (agent === "main" ? {} : { agentId: agent });
  return {
    raise,
    load: (mod) => void mods.unshift(mod),
    begin: async () => (await raise("session.start", { cwd: "/work" }), settle()),
    start: (turnId, text, agent = "main") => raise("turn.start", { turnId, text, ...of(agent) }),
    /** One request: `during` happens while it streams, and it is answered with `usage`, or not at all when that is null. The
     * step's own answer says the usage too. `broken`, its stream ended early, and Claude Code asked again without streaming:
     * then no stop comes, and the step's answer alone says it. `calls` is how many tool calls the answer lists, and null for an
     * answer with no list. */
    step: async (turnId, index, usage, { agent = "main", model = "claude-opus-5-6", effort = "high", during = async () => {}, broken = false, calls = 0 } = {}) => {
      const [mod] = mods;
      const stream = mod.get("turn.step")(state.$, { turnId, index, model, effort, ...of(agent) }, async function* () {
        await during();
        yield { kind: "text", index: 0, text: "Working. " };
        if (!broken) yield { kind: "stop", stopReason: "end_turn", usage };
        return { turnId, index, answer: "Working. ", ...(calls !== null && { toolUses: Array(calls).fill({ name: "Bash", input: {} }) }), stopReason: usage && "end_turn", usage };
      });
      for await (const _ of stream);
    },
    end: (turnId, answer, { agent = "main", reason = "answer" } = {}) => raise("turn.complete", { turnId, answer, reason, ...of(agent) }),
    /** A launch, or with `resume` a wake: `before` is what comes before it returns to the mod. */
    spawn: (id, prompt, { before = async () => {}, listed = true, answer = {}, ...e } = {}) =>
      raise("agent.spawn", { tool_use_id: "toolu_1", prompt, subagentType: "general-purpose", background: false, ...e }, async () => {
        if (listed && !state.list.some((a) => a.id === id)) state.list.push(entry(id));
        await before();
        return { agentId: id, model: "claude-opus-5-6", ...answer };
      }),
  };
};

// What the tests of `work` share, plugin-work.test.mjs and plugin-work-posts.test.mjs. An app that takes `work` answers so.
export const TOOK = async () => ({ status: 200, text: '{"want":[],"work":true}' });
/** A session that has begun, with a copy of the mod, on an app that takes `work` unless `fetch` says otherwise. */
export async function session(options = {}) {
  const state = mac({ run: async () => assert.fail("no usage asked"), fetch: TOOK, ...options });
  const cc = claude(state, await load());
  await cc.begin();
  return { state, cc };
}
/** Fires each timer that waits, in turn, for a few rounds, a millisecond after what came before. */
export const drain = async (state, rounds = 4) => {
  for (let i = 0; i < rounds; i++) {
    clock.offset++;
    await settle();
    for (const fire of state.calls.timers.splice(0)) fire();
  }
  await settle();
};
export const posts = (state) => state.calls.fetch.filter((f) => f.url.endsWith("/v2/session")).map((f) => f.body);
export const said = (state) => posts(state).flatMap((p) => p.work ?? []);
/** The last that was said of a turn, or undefined. `of` picks its fields. */
export const last = (state, turn, ...of) => {
  const found = said(state).findLast((t) => t.turn === turn);
  return found && of.length > 0 ? Object.fromEntries(of.filter((k) => k in found).map((k) => [k, found[k]])) : found;
};
