// A person's own rates, from agents that are all alike, so that each rate is a division done by hand.
import assert from "node:assert/strict";
import { test } from "node:test";
import { fromRecord, standard } from "../board/rates.mjs";
import { read } from "./tree.mjs";

const agent = { model: "opus-5-6", effort: "medium", type: "general-purpose", ended: 1, requests: 6, steps: 10, start: 10000, last: 20000, cached: 0.5, written5m: 15000, written1h: 0, output: 6000, lastOutput: 1000, brief: 1000 };

test("thirty agents of a model give its rates, and twenty-nine do not", () => {
  const { opus, sonnet } = fromRecord(Array(30).fill(agent)).models;
  assert.equal(opus.agents, 30);
  assert.equal(opus.start, 9620);        // 10,000 less the 1,000 characters of its brief at 0.38 tokens
  assert.equal(opus.perRequest, 2);      // 10 steps over the 5 requests before the last
  assert.equal(opus.rewritten, 1);       // 15,000 written, of 20,000 less the 5,000 that were cached
  assert.equal(opus.output.medium, 500); // 6,000 less the report's 1,000, over 10 steps
  assert.equal(opus.output.high, 600);   // no agent at high, so the medium one turned to it, at 1.2
  assert.equal(opus.report, 1000);
  assert.equal(opus.keeps, "write");
  // Its context grew by 10,000. 5,000 of it were written on the way and 200 are 10 calls at 20, so its steps brought 4,800 back.
  const { first, fades } = opus.back;
  assert.ok(Math.abs(first * fades * Math.log(1 + 10 / fades) - 4800) < 48);   // one percent, because both are kept as whole numbers
  const base = JSON.parse(read("board/rates-default.json")).models;
  assert.deepEqual(sonnet, { ...base.sonnet, onRecord: 0 });
  assert.deepEqual(fromRecord(Array(29).fill(agent)).models.opus, { ...base.opus, onRecord: 29 });
});

test("an agent that wrote over three times what its context came to was compacted, and teaches nothing", () => {
  const compacted = { ...agent, written5m: 50000, ended: 2 };   // and its last context explains 15,000
  assert.deepEqual(fromRecord([...Array(30).fill(agent), ...Array(10).fill(compacted)]), fromRecord(Array(30).fill(agent)));
});

test("a model with no list price yet teaches nothing, and the one before it does", () => {
  const { opus } = fromRecord([...Array(30).fill(agent), ...Array(30).fill({ ...agent, model: "opus-9-9", ended: 2 })]).models;
  assert.deepEqual([opus.model, opus.agents], ["opus-5-6", 30]);
});

test("the rates of a person with no record price each family by its newest model", () => {
  const { models } = JSON.parse(read("board/vendor/prices/prices.json")), rates = standard();
  for (const family of Object.values(rates.models)) for (const kind of ["input", "read", "write", "writeHour", "output"]) assert.equal(family.price[kind], models[family.model][kind]);
  assert.equal(rates.week, null);
});
