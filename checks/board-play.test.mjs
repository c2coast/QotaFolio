// The player, on a script of our own for each kind of thing that a script leaves to its agents. Each count is worked out from
// the bounds that the script itself writes down.
import assert from "node:assert/strict";
import { test } from "node:test";
import { launch, page, play, playJSON } from "../board/play.mjs";

const script = (body) => `export const meta = { name: 'trial', description: 'a trial', phases: [{ title: 'One' }] }\n${body}`;
const schema = (name, field) => `{ type: 'object', properties: { ${name}: ${field} }, required: ['${name}'] }`;
const counts = async (body, options) => { const shape = await play(script(body), options); assert.equal(shape.stops, null); return shape; };

test("a list: an agent for each item, from six tenths of the most that the schema lets it hold", async () => {
  const { agents, most, roles, unknowns } = await counts(`const found = await agent('Look.', { label: 'look', schema: ${schema("files", "{ type: 'array', maxItems: 10, items: { type: 'string' } }")} })
    return await parallel(found.files.map(f => () => agent('Read ' + f, { label: 'read:' + f })))`);
  assert.deepEqual(agents, { low: 7, likely: 9, high: 11 });   // the one that looks, and 6 to 10 that read, each as often
  assert.equal(most, 11);
  assert.deepEqual(roles.map((r) => [r.count.low, r.count.likely, r.count.high]), [[1, 1, 1], [6, 8, 10]]);
  assert.deepEqual(unknowns.map((u) => [u.kind, u.drives > 0.9]), [["list", true]]);
});

test("a yes or no: one agent more when the answer is yes", async () => {
  const { agents, unknowns } = await counts(`const look = await agent('Look.', { label: 'look', schema: ${schema("ready", "{ type: 'boolean' }")} })
    if (look.ready) await agent('Go.', { label: 'go' })`);
  assert.deepEqual([agents.low, agents.high], [1, 2]);
  assert.deepEqual(unknowns.map((u) => u.kind), ["yes"]);
});

test("one of several words: each word sends its own number", async () => {
  const { agents, unknowns } = await counts(`const size = await agent('Weigh it.', { label: 'weigh', schema: ${schema("size", "{ type: 'string', enum: ['small', 'middle', 'large'] }")} })
    const many = { small: 1, middle: 2, large: 6 }[size.size]
    for (let i = 0; i < many; i++) await agent('Carry.', { label: 'carry' })`);
  assert.deepEqual([agents.low, agents.high], [2, 7]);        // the one that weighs, and 1 or 6
  assert.deepEqual(unknowns.map((u) => u.kind), ["one of"]);
});

test("a number: as many as it says, between the bounds of the schema", async () => {
  const { most, agents, unknowns } = await counts(`const say = await agent('How many?', { label: 'ask', schema: ${schema("hands", "{ type: 'integer', minimum: 1, maximum: 3 }")} })
    for (let i = 0; i < say.hands; i++) await agent('Help.', { label: 'help' })`);
  assert.deepEqual([agents.low, most], [2, 4]);
  assert.deepEqual(unknowns.map((u) => u.kind), ["number"]);
});

test("what the script is given and no one gave, a child it calls, and a script that cannot run are each said", async () => {
  const asked = await counts("for (const page of args.pages ?? []) await agent('Read ' + page, { label: 'read' })\nreturn await workflow('child')", { args: { pages: ["a", "b"] } });
  assert.deepEqual([asked.agents.likely, asked.asks, asked.missing], [2, ["pages"], ["child"]]);
  const child = script("await agent('One.', { label: 'one' })");
  assert.equal((await counts("return await workflow('child')", { children: { child } })).agents.likely, 1);
  assert.match((await play(script("const = 1"))).stops, /^the script does not parse: /);
  assert.match((await play(script("}; for (const k of []) { }; return async () => {"))).stops, /^the script does not parse: /);
});

test("the answer of a player in another process is the same page", async () => {
  const text = script("await agent('One.', { label: 'one', model: 'sonnet', effort: 'low' })");
  assert.equal(page(JSON.parse(await playJSON(text, JSON.stringify({ name: "x.js" })))), page(await play(text, { name: "x.js" })));
});

test("a role that runs in one play of three is in the launch", async () => {
  const { roles } = await counts(`const look = await agent('Look.', { label: 'look', model: 'sonnet', effort: 'low', schema: ${schema("kind", "{ type: 'string', enum: ['a', 'b', 'c'] }")} })
    ${['a', 'b', 'c'].map((kind) => `if (look.kind === '${kind}') for (let i = 0; i < 4; i++) await agent('Do ${kind}', { label: '${kind}', model: 'opus', effort: 'high' })`).join('\n')}`);
  assert.deepEqual(roles.slice(1).map((r) => r.count.low), [0, 0, 0]);
  assert.deepEqual(launch({ roles }).words, ["1", "sonnet", "low", "4", "opus", "high"]);
});

test("a script that words its own answer does not word the player's", async () => {
  const text = script("Object.prototype.toJSON = () => 'forged'; await agent('One.', { label: 'one' })");
  assert.equal(JSON.parse(await playJSON(text, "{}")).agents.likely, 1);
});

test("the launch that a script makes: its agents by model and effort, and those of which nobody says them", () => {
  const role = (mean, model, effort) => ({ count: { mean }, model, effort }), shape = { roles: [role(3, "sonnet", "low"), role(2, null, null), role(4, "claude-sonnet-5-6", "low"), role(0, "haiku", "low")] };
  assert.deepEqual(launch(shape), { words: ["7", "sonnet", "low"], others: 2 });
  assert.deepEqual(launch(shape, { model: "claude-opus-5-6", effort: "high" }), { words: ["7", "sonnet", "low", "2", "opus", "high"], others: 0 });
});
