// `/deck`, the plugin's one command: what it asks the app for each thing a person types after it, and what he reads for
// each answer. The app owns whether a session's Deck may show and what each word means, so the mod sends the word as it
// was typed, trimmed and in lower case, and prints the app's sentence as text for the person and not for the model.
// When there is none, he still reads one, which says why and what to do. `qfv room` types it into a real session.
// It runs on the harness of plugin.test.mjs. Every request and every sentence here is written by hand.
import assert from "node:assert/strict";
import { test } from "node:test";
import { DANGLING, MISSING, QOTA, begin, elapse, hook, mac, refused, settle } from "./plugin-harness.mjs";

const POST = "http://qotafolio/v2/session";
const DECK = "http://qotafolio/v1/deck";
const OFF = "The Deck is off for this session. /deck turns it on.";
const noUsage = async () => assert.fail("no usage asked");

/** An app that takes each post and answers `/deck` as `deck` does. */
const app = (deck) => async (url) => (url.startsWith(DECK) ? deck(url) : { status: 200, text: '{"want":[]}' });
const says = (text, status = 200) => app(async () => ({ status, text }));

/** A session that has begun, in which a person types `/deck` and then `args`: what the hook answers. */
async function type(state, args = "") {
  await begin(state);
  return hook("command.run")(state.$, { command: "deck", args }, () => assert.fail("the plugin's own /deck is passed on"));
}

test("the session's start registers one command, and one typed while a turn runs reaches the app at once", async () => {
  const state = mac({ run: noUsage });
  await begin(state);
  assert.deepEqual(state.calls.commands, [
    { name: "deck", description: "Turn QotaFolio's Deck off or on for this session", argumentHint: "[on|off]", immediate: true },
  ]);
});

// Measured on Claude Code 2.1.332 and 2.1.358, with a skill `deck` in the session's project: the registration rejects
// with these words, and the hook on `command.run` still gets the person's own /deck.
test("a person with a /deck of his own keeps it, and the session still gets both tools", async () => {
  const state = mac({
    run: noUsage,
    fetch: app(() => assert.fail("a /deck that is not the plugin's asks the app nothing")),
    command: async () => Promise.reject(new Error('qotafolio: $.command.register: "/deck" refused: it is the user\'s /deck')),
  });
  await begin(state);
  assert.deepEqual(state.calls.registered.map((t) => t.name), ["usage", "room"]);
  const his = { command: "deck", args: "about the third quarter" };
  assert.deepEqual(await hook("command.run")(state.$, his, async (e) => ({ text: `his own, with ${e.args}` })), { text: "his own, with about the third quarter" });
});

for (const [typed, asked] of [
  ["", DECK],
  ["  ", DECK],
  ["on", `${DECK}?say=on`],
  ["off", `${DECK}?say=off`],
  [" OFF ", `${DECK}?say=off`],
  ["Turn it off", `${DECK}?say=turn%20it%20off`],
  ["on&say=off", `${DECK}?say=on%26say%3Doff`],
]) {
  test(`/deck with ${JSON.stringify(typed)} after it posts the Room, then asks the app ${asked.replace("http://qotafolio", "")}, with a three second wait`, async () => {
    const state = mac({ run: noUsage, fetch: says(OFF) });
    await type(state, typed);
    // The start's post, then a post before the question, so that the hub knows whose room the session sits in.
    assert.deepEqual(state.calls.fetch.map((f) => [f.init.method, f.url, f.init.timeoutMs]), [["POST", POST, 300], ["POST", POST, 300], ["POST", asked, 3000]]);
  });
}

test("the app's sentence is printed as it says it, trimmed, as text for the person and not for the model", async () => {
  assert.deepEqual(await type(mac({ run: noUsage, fetch: says(OFF) })), { text: OFF, isTextDisplayOnly: true });
  const usage = "Type /deck, /deck on or /deck off.";
  assert.deepEqual(await type(mac({ run: noUsage, fetch: says(`${usage}\n`) }), "sideways"), { text: usage, isTextDisplayOnly: true });
});

const NOT_INSTALLED = "QotaFolio is not installed, or it has not been opened since it was installed. Open QotaFolio once, then type /deck again.";
const NOT_RUNNING = "QotaFolio is not running, so the Deck cannot be turned off or on. Open QotaFolio, then type /deck again.";
const OLDER = "QotaFolio is older than its plugin and does not know /deck. Quit QotaFolio and open it again, or update it, then type /deck again.";
const failed = (what) => app(refused(`qotafolio: $.http.fetch(${DECK}) over hub.sock ${what}`));

for (const [what, there, said] of [
  ["there is no QotaFolio", { real: MISSING }, NOT_INSTALLED],
  ["the link leads nowhere", { real: DANGLING }, NOT_INSTALLED],
  ["the qota is not an app's", { real: "/opt/homebrew/bin/qota" }, "~/.local/bin/qota is not QotaFolio's command, so the Deck cannot be turned off or on."],
  ["there is no socket file", { fetch: failed("failed: ENOENT: ENOENT: Was there a typo?") }, NOT_RUNNING],
  ["nobody listens at the socket", { fetch: failed("failed: ECONNREFUSED: ECONNREFUSED") }, NOT_RUNNING],
  ["the app does not answer", { fetch: failed("aborted: no complete answer within 3000ms") }, "QotaFolio did not answer within 3 seconds. Look at the Deck before you type /deck again."],
  ["the app is older than its plugin", { fetch: says("QotaFolio has no question POST /v1/deck.\n", 404) }, OLDER],
  ["the app is so old that it refuses the session's post", { fetch: async () => ({ status: 410, text: "" }) }, OLDER],
  ["the app refuses the question", { fetch: says("The process that asked has ended.\n", 400) }, "QotaFolio could not turn the Deck off or on: The process that asked has ended."],
  ["the request fails in another way", { fetch: failed("failed: EPIPE: broken pipe") }, "QotaFolio could not turn the Deck off or on: EPIPE: broken pipe"],
]) {
  test(`when ${what}, the person reads why`, async () => {
    assert.deepEqual(await type(mac({ run: noUsage, ...there })), { text: said, isTextDisplayOnly: true });
  });
}

// Claude Code 2.1.332 ignores a request's timeout and waits thirty seconds, and skips the hook of a command after ten
// with a line for a programmer. So the mod keeps its own time.
test("an app that hangs is given three seconds, and the person is told to look at the Deck before he types /deck again", async () => {
  const held = [];
  const state = mac({ run: noUsage, fetch: () => new Promise((answer) => held.push(answer)) });
  await begin(state);
  const said = hook("command.run")(state.$, { command: "deck", args: "off" }, null);
  await settle();
  assert.deepEqual(state.calls.timers.filter((t) => !t.cancelled).map((t) => t.ms), [3000]);
  await elapse(state);
  assert.deepEqual(await said, { text: "QotaFolio did not answer within 3 seconds. Look at the Deck before you type /deck again.", isTextDisplayOnly: true });
  // The app wakes, and takes the posts it was sent.
  for (let i = 0; i < 3; i++) {
    for (const answer of held.splice(0)) answer({ status: 200, text: '{"want":[]}' });
    await elapse(state);
  }
  assert.deepEqual([...new Set(state.calls.fetch.map((f) => f.url))], [POST]);
});

test("an app that takes the session's post and hangs on the press is given three seconds too", async () => {
  const state = mac({ run: noUsage, fetch: app(() => new Promise(() => {})) });
  await begin(state);
  const said = hook("command.run")(state.$, { command: "deck", args: "off" }, null);
  await elapse(state);
  assert.equal((await said).text, "QotaFolio did not answer within 3 seconds. Look at the Deck before you type /deck again.");
});

test("a session that began before QotaFolio was opened finds it at the next /deck", async () => {
  const state = mac({ real: MISSING, run: noUsage, fetch: says(OFF) });
  assert.equal((await type(state)).text, NOT_INSTALLED);
  state.link.real = QOTA;
  assert.equal((await hook("command.run")(state.$, { command: "deck", args: "" }, null)).text, OFF);
});
