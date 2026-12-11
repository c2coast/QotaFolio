// The harness of the plugin's rules: the mod loaded with a hand-made `on` and `$`, and the Mac as the mod sees it.
// plugin.test.mjs and plugin-limits.test.mjs run on it.
import assert from "node:assert/strict";
import { register, TOOL } from "../plugin/mod/register.ts";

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

// The mod reads Date.now(); a timer the test runs moves it on by the timer's wait. A mod that posts in a
// loop with no wait never lets a timer of the test run, so the clock stops it at its fuse with an error.
export const clock = { offset: 0, reads: 0, fuse: Infinity };
export const now = Date.now;
Date.now = () => {
  if (++clock.reads > clock.fuse) throw new Error("the mod posts in a loop that never waits");
  return now() + clock.offset;
};

export const SOCKET = "/Users/someone/Library/Application Support/net.c2coast.QotaFolio/hub.sock";

// What `$.state.get` answers for the engine's focus: Claude Code 2.1.332 holds no such value, and answers so.
export const NO_FOCUS = { version: 0 };

// The Mac as the mod sees it. `run` answers `qota usage`; `qota socket` prints SOCKET. `fetch` answers the
// app's socket; by default it never answers, as a paused app. `focus` answers the read of the engine's focus.
export function mac({ real = QOTA, run, fetch = () => new Promise(() => {}), session = {}, focus = async () => NO_FOCUS }) {
  const calls = { run: [], registered: [], fetch: [], timers: [], state: [] };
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
    state: {
      // The mod reads it with a catch, so a test asserts on `calls.state` too.
      get: async (ref) => {
        calls.state.push(ref);
        return ref?.plugin === "engine" && ref?.key === "focus" && Object.keys(ref).length === 2
          ? focus()
          : assert.fail(`${MOD} read the state ${JSON.stringify(ref)}. The plugin reads only the engine's focus.`);
      },
    },
    clock: { after: (ms, fn) => (calls.timers.push(() => ((clock.offset += ms), fn())), { cancel() {} }) },
  };
  const $ = new Proxy({}, {
    get: (_, noun) => allowed[noun] ?? assert.fail(`${MOD} reached $.${String(noun)}. The plugin holds no call but the ones it names.`),
  });
  return { $, calls, link };
}
export const hook = (event, tool) => hooks.find((h) => h.event === event && (tool === undefined || h.matcher?.tool === tool)).hook;
export const answer = async (state) => hook("tool.call", TOOL)(state.$, {}, null);


export const settle = async () => {
  for (let i = 0; i < 20; i++) await new Promise((r) => setImmediate(r));
};
export const begin = async (state) => {
  await hook("session.start")(state.$, { cwd: "/work" }, async (e) => e);
  await settle();
};
export const spawn = (state, agentId) =>
  hook("agent.spawn")(state.$, { description: `agent ${agentId}`, prompt: "Go.", tool_use_id: "toolu_1" }, async () => ({ agentId, model: "claude-haiku-5-5" }));
export const refused = (message) => () => Promise.reject(Object.assign(new Error(message), { name: "HooksError" }));
