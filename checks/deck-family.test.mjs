// Branch's form: the richest of L, M, S and XS that leaves the transcript its lines and takes at most 56 percent of the
// body. Every letter is one wide; a row is 13 high and a live line 15, so each answer is counted by hand. The tree's
// indent is 16, a reading and its name are 7 apart, and a family keeps 6 under the transcript in L and M, 3 in S and XS.
import assert from "node:assert/strict";
import { test } from "node:test";
import { planFamily } from "../deck/family.js";

const z = { sl: 15, kl: 13, ks: 10 };
const ctx = (width, bodyHeight, readingWidth = 1000) => ({ z, fonts: {}, width, bodyHeight, readingWidth, measureOf: () => (text) => text.length });
const agent = (name, percent, extra = {}) => ({ key: name, name, rightToLeft: false, context: { percent, band: "plenty" }, state: "working", newest: { kind: "prose", sentences: [`${name} is at work.`] }, ...extra });
const family = (agents, finished = 0) => ({ model: "sonnet", effort: "low", agents, finished });

test("a tall body takes L: a row for each agent and its newest line", () => {
  // 200 high: 13 lines, so the transcript keeps 3; the cap is 112 (56 percent). The family line, then two rows for each.
  const plan = planFamily(family([agent("parser", 28), agent("writer", 61)]), ctx(300, 200));
  assert.deepEqual([plan.form, plan.height, plan.rows.map((row) => row.type)], ["L", 65, ["root", "agent", "live", "agent", "live"]]);
});

test("an agent's own agents hang one level further in, in L", () => {
  const kid = agent("checker", 9);
  const plan = planFamily(family([agent("writer", 61, { family: family([kid]) })]), ctx(300, 200));
  assert.deepEqual(plan.rows.map((row) => [row.type, row.depth ?? null]), [["root", null], ["agent", 0], ["live", null], ["agent", 1]]);
});

test("where L does not fit but M does, each agent keeps its row and the rest are counted", () => {
  // 120 high: 8 lines, the transcript keeps 3, cap min(67, 120 - 45 - 6) = 67: five rows of 13 at most.
  // L needs two rows an agent and does not reach four agents; M shows three, then "+2 more" and the finished.
  const agents = ["one", "two", "three", "four", "five"].map((name, i) => agent(name, i));
  const plan = planFamily(family(agents, 1), ctx(300, 120));
  assert.equal(plan.form, "M");
  assert.deepEqual(plan.rows.at(-1), { type: "tail", more: 2, done: 1 });
  assert.equal(plan.rows.filter((row) => row.type === "agent").length, 3);
});

test("a short body takes S, one line of agents", () => {
  // 40 high: 2 lines, the transcript keeps 1. L and M have a cap of 19, room for no agent. S has 22, and needs 13.
  const plan = planFamily(family([agent("parser", 28), agent("writer", 61)]), ctx(300, 40));
  assert.deepEqual([plan.form, plan.inline, plan.shown], ["S", false, 2]);
});

test("a wide card with no room below puts the one line beside the transcript, in the corner", () => {
  // 20 high: one line, which the transcript keeps. 600 wide with a reading width of 300 leaves 286 beside it.
  const plan = planFamily(family([agent("parser", 28)]), ctx(600, 20, 300));
  assert.deepEqual([plan.form, plan.inline, plan.width], ["S", true, 286]);
});

test("a small card shows the mark on its last line, with the count at work, or the finished when none is", () => {
  const working = planFamily(family([agent("parser", 28), agent("writer", 61)], 3), ctx(200, 20, 150));
  assert.deepEqual([working.form, working.inline, working.rows[0].text], ["XS", true, "2"]);
  const done = planFamily(family([], 3), ctx(200, 20, 150));
  assert.equal(done.rows[0].text, "✓3");
});

test("a failed agent says so in place of its percent", () => {
  const failed = agent("style check", 12, { state: "failed", failure: { word: "Failed", reason: "usage limit" } });
  const plan = planFamily(family([failed]), ctx(300, 200));
  const row = plan.rows.find((r) => r.type === "agent");
  assert.deepEqual([row.reading, row.bad, row.band], ["Failed", true, null]);
});
