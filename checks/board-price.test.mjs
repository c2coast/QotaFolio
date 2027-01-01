// The price of a conversation, at rates round enough to work it out on paper. A unit here is a token's price a million times.
import assert from "node:assert/strict";
import { test } from "node:test";
import { beside, besidePage, figure, page, price } from "../board/price.mjs";

const effort = (n) => ({ low: n, medium: n, high: n, xhigh: n, max: n });
// Read 1, write 2, output 4 for a token. A start of 1,000 tokens, none of it cached. A step leaves 100 tokens, and the 50 it writes.
const model = { price: { input: 0, read: 1, write: 2, writeHour: 2, output: 4 }, keeps: "write", start: 1000, cached: 0, rewritten: 1, perRequest: 1, back: { first: 0, fades: 10 }, output: effort(50), report: 0, moreSteps: effort(1) };
const rates = {
  models: { opus: model }, perStep: 100, tokensPerChar: 1, longestRead: 25000, picture: 2000, holds: 1e6, compacted: 500, spread: { own: 0, public: 0, job: 0 }, week: null,
  lead: { model: "opus", effort: "high", context: 0, requestsEach: 1, mostAwake: 4, written: 0, output: 0, brief: 0, report: 0, keeps: "writeHour" },
};
const drawing = (count) => ({
  name: "One page", jobs: [{ id: "J1", does: "write it", reads: ["a.md"], times: { n: count }, steps: 2 }],
  crew: [{ id: "C1", jobs: ["J1"], by: "subagent", model: "opus", effort: "high", count }],
});
const sizes = () => [{ path: "/a.md", chars: 1000 }];
const near = (is, wanted) => assert.ok(Math.abs(is * 1e6 - wanted) < 1e-6, `${is * 1e6} and not ${wanted}`);

test("one agent's start, file and steps come to what they come to on paper", () => {
  const p = price(drawing(1), rates, sizes), c = p.crew.C1;
  near(c.starts, 4000);    // 1,000 written at 2, and read again by the 2 requests that follow at 1
  near(c.reading, 3500);   // 1,000 written at 2, opened in the first step, so at half a step in, and read again 1.5 times
  near(c.steps, 1300);     // 2 steps of 150 tokens: 300 written at 2, read again once on the average, and 100 tokens of output at 4
  near(p.total.likely, 8800);
  assert.equal(c.requests, 3);
  assert.equal(c.context, 2300);
  assert.equal(p.total.low, p.total.high);   // these rates have no spread
});

test("a conversation that reaches what one holds is compacted, and goes on with what was kept", () => {
  const c = price({ ...drawing(1), jobs: [{ ...drawing(1).jobs[0], reads: [] }] }, { ...rates, holds: 1150 }, sizes).crew.C1;
  // It is full after the first of its 2 steps. Reading 1,150 once more and writing down 500, at a tenth of output and once at 2, is 2,350.
  near(c.starts, 5850);    // 1,000 written at 2 and read again once, the 2,350, and the 500 read by the step that is left
  near(c.steps, 1150);     // twice one step of 150 tokens at 2, read again half a time, and 50 tokens of output at 4
  assert.deepEqual([c.compacted, c.context], [1, 650]);
});

test("a figure on everybody's rates is drawn as much wider as its spread says, on the same draws", () => {
  // Nothing is read again and nothing is started, so the price goes as the steps do.
  const flat = { ...model, start: 0, price: { ...model.price, read: 0 } }, wide = { ...rates, spread: { own: 0.1, public: 0.2, job: 0 } };
  const width = (opus) => { const { total } = price({ ...drawing(1), jobs: [{ ...drawing(1).jobs[0], reads: [] }] }, { ...wide, models: { opus } }, sizes); return Math.log(total.high / total.low); };
  assert.ok(Math.abs(width(flat) / width({ ...flat, agents: 30 }) - 2) < 1e-9);
});

test("what the lead does itself reads its conversation at every request, and is kept for an hour", () => {
  const lead = { ...rates, models: { opus: { ...model, price: { ...model.price, writeHour: 3 } } } };
  const own = { ...drawing(1), jobs: [{ ...drawing(1).jobs[0], reads: [] }], crew: [{ id: "C1", jobs: ["J1"], by: "session" }], lead: { context: 1000 } };
  const c = price(own, lead, sizes).crew.C1;
  near(c.starts, 3000);    // 1,000 read by each of its 3 requests
  near(c.steps, 1600);     // 300 written at 3, read again once on the average, and 100 tokens of output at 4
});

test("two agents take twice what one takes, and two ways of a work are laid side by side", () => {
  near(price(drawing(2), rates, sizes).total.likely, 17600);
  const b = beside(drawing(1), drawing(2), rates, sizes);
  assert.deepEqual([b.likely, b.low, b.high, b.less], [2, 2, 2, 0]);
});

test("an account whose record has a price for every model of the work has a share of its week, and another is named", () => {
  const studio = { of: "Studio", opus: 0.0044 }, barn = { of: "Barn", fable: 1 }, own = (week) => ({ ...rates, models: { opus: { ...model, onRecord: 12 } }, fewest: 30, week, halfUntil: "2027-01-04T00:00:00Z" });
  const p = price(drawing(1), own([barn, studio]), sizes), said = figure(p, own([barn, studio]));
  assert.ok(Math.abs(p.week[0].likely - 0.02) < 1e-12);   // 0.0088 units, at 0.0044 for one percent: two percent
  assert.deepEqual(said, [
    "**About 2.0% of a week on Studio**, and in eight cases of ten between 2.0% and 2.0%.",
    "Usage counts half until 2027-01-04, and that is in the figure. From then on the same work takes twice the share.",
    "What it takes of a week on Barn is not known yet: too little work of its models is on record there, and the share comes as Claude Code does more of it.",
    "On Opus this figure is weaker than it will be, and its range is wider for that: 12 of this person's own agents are on record, and until there are 30 a step is taken to cost what it does in public records of other people's agents.",
  ]);
  const none = { ...own([studio]), models: { opus: { ...model, onRecord: 0 } } };
  assert.match(figure(price(drawing(1), none, sizes), none).at(-1), /: none of this person's own agents is on record yet, and until there are 30 a step /);
  assert.equal(price(drawing(1), own([barn]), sizes).week, null);
  const learned = { ...own([studio]), models: { opus: { ...model, agents: 30 } } };
  assert.equal(figure(price(drawing(1), learned, sizes), learned).length, 2);
});

test("with no record, with no account and with no agent the page says what it does not know, in words", () => {
  const p = price(drawing(1), rates, sizes), program = { ...drawing(1), crew: [{ id: "C1", jobs: ["J1"], by: "program" }] }, none = price(program, rates, sizes);
  assert.deepEqual(figure(p, rates), [
    "No record of this person's work is at hand, so what a step takes is everybody's figure, and nothing says what share of a week the work is.",
    "In eight cases of ten it takes between 1.0 and 1.0 times what the likely case takes.",
  ]);
  assert.match(figure(p, { ...rates, week: [] })[0], /^No Claude account with a week is on record/);
  assert.deepEqual(figure(none, rates), ["No agent does any of it, so it takes nothing of a week."]);
  assert.doesNotMatch(page(program, none, rates) + besidePage(program, none, drawing(1), p, {}, rates), /NaN|undefined|Infinity/);
});

test("a file that is not there is said, and the page names shares and never a unit", () => {
  const p = price(drawing(1), rates, () => null), text = page(drawing(1), p, rates);
  assert.deepEqual(p.notes, ["a.md was not found, so it counts as one ordinary step."]);
  assert.match(text, /- \*\*C1, 100%\*\*: 1 opus agent at high, on J1\./);
  assert.doesNotMatch(text, /\$|\bdollars?\b|\bunits?\b/i);
});
