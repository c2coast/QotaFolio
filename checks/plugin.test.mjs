// The plugin does two things and nothing else: one tool, `usage`, whose answer is what `qota usage`
// prints, and one fixed sentence at the end of the Agent tool's description. The rule loads the mod
// with a hand-made `on` and `$`, so it runs with no Claude Code binary. The `$` it hands out holds the
// four calls the mod may make, and any other call, a write or a request, fails the rule.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { register, SENTENCE, TOOL } from "../plugin/mod/register.ts";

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

function mac({ real = QOTA, run }) {
  const calls = { run: [], registered: [] };
  const allowed = {
    tool: { register: async (tool) => void calls.registered.push(tool) },
    env: { get: async (name) => (name === "HOME" ? HOME : undefined) },
    fs: {
      stat: async (path, options) =>
        path === LINK && options?.resolve === true ? stat(real) : assert.fail(`${MOD} asked for ${path} ${JSON.stringify(options)}, not ${LINK} resolved.`),
    },
    process: { run: async (argv, init) => (calls.run.push({ argv, init }), run()) },
  };
  const $ = new Proxy({}, {
    get: (_, noun) => allowed[noun] ?? assert.fail(`${MOD} reached $.${String(noun)}. The plugin holds no call but the four it names.`),
  });
  return { $, calls };
}
const answer = async (state) => hooks.find((h) => h.event === "tool.call").hook(state.$, {}, null);

test("the module registers exactly three hooks: the tool at the session's start, its call, and Agent's description", () => {
  const shape = hooks.map((h) => `${h.event} ${JSON.stringify(h.matcher ?? null)}`);
  assert.deepEqual(shape, [
    "session.start null",
    `tool.call ${JSON.stringify({ tool: TOOL })}`,
    `tool.describe ${JSON.stringify({ tool: "Agent" })}`,
  ]);
});

test("the plugin's files name that one module and the name qotafolio", () => {
  const json = (p) => JSON.parse(readFileSync(new URL(`../plugin/${p}`, import.meta.url), "utf8"));
  assert.deepEqual(json("hooks/hooks.json").modules, ["../mod/register.ts"]);
  assert.equal(json(".claude-plugin/plugin.json").name, "qotafolio");
});

test("the tool is registered once, with no input", async () => {
  const state = mac({ run: async () => assert.fail("nothing runs at the session's start") });
  await hooks[0].hook(state.$, {}, async (e) => e);
  assert.equal(state.calls.registered.length, 1);
  const [tool] = state.calls.registered;
  assert.equal(tool.name, "usage");
  assert.deepEqual(tool.inputSchema, { type: "object", properties: {} });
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
