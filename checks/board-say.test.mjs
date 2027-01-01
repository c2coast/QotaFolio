// The expert's page held against what was printed, on a print of a few lines.
import assert from "node:assert/strict";
import { test } from "node:test";
import { misplaced, numbersIn, ofHisOwn } from "../board/backed.mjs";
import { say } from "../board/say.mjs";

const printed = "- **C1, 64%**: 1 opus agent at high, on J1. 42 steps.\n- **C2, 36%**: 1 opus agent at high, on J2. 21 steps.";
const end = { id: "E1", what: "a painted fence" };
const drawing = {
  name: "The fence", ends: [end], open: [{ id: "O1", question: "which colour the fence gets", settledBy: null }],
  jobs: [{ id: "J1", does: "sand every plank smooth", kind: "make", for: ["E1"], needs: ["O1"] }, { id: "J2", does: "brush varnish over the gate", kind: "make", for: ["E1"] }],
  crew: [{ id: "C1", jobs: ["J1"] }, { id: "C2", jobs: ["J2"] }],
};
const way = { drawing, text: printed, price: { total: { likely: 100 }, jobs: { J1: { units: 64 }, J2: { units: 36 } } } };
const against = (page, more) => say(page, { read: "The work is 3 pages, 1,250 tokens.", old: [], ways: [way], ...more });

test("a printed figure, a rounded one and what two of them come to are backed, and a figure of one's own is not", () => {
  assert.deepEqual(ofHisOwn("It is 64% and 36%, so 28 points apart, on 42 steps. The pages hold about 1,300 tokens.", [printed, "1,250 tokens"]), []);
  assert.deepEqual(ofHisOwn("It takes 77 hours.", [printed]).map((f) => f.value), [77]);
  assert.deepEqual(ofHisOwn("With 3 agents on Opus 5.5 it takes 0.37 times as much.", [printed]).map((f) => f.value), [0.37]);
  assert.deepEqual(numbersIn("At S1:20 stand 2 thousand words of 2026-01-04.").map((f) => f.value), [2000]);
});

test("a share printed for one part and given to another is said, and given to its own it is not", () => {
  assert.equal(misplaced("To brush varnish over the gate is 64%.", [printed], [drawing]).length, 1);
  assert.deepEqual(misplaced("To sand every plank smooth is 64%.", [printed], [drawing]), []);
});

test("the page names what is undecided, and a figure of a drawing that has changed since is called old", () => {
  const right = "To sand every plank smooth is 64%. It is still open which colour the fence gets.";
  assert.deepEqual(against(right), []);
  assert.match(against("To sand every plank smooth is 64%.").join("\n"), /^What is undecided .*\n- O1 \(which colour the fence gets\): 64% of the work hangs on it\.$/);
  assert.match(against(`${right}\n\nIt was 77% before.`, { old: ["- **C1, 77%**: 1 opus agent"] }).join("\n"), /^Figures of a drawing that has changed since\./);
});

test("an end that the better way gives up is asked for on the page", () => {
  const better = { ...way, drawing: { ...drawing, name: "The gate alone", ends: [{ id: "E2", what: "a shining gate" }], open: [], jobs: [{ ...drawing.jobs[0], for: ["E2"], needs: [] }, { ...drawing.jobs[1], for: ["E2"] }] } };
  const [gone] = against("The gate is 36% of it.", { ways: [way, better] });
  assert.match(gone, /^What the better way no longer gives, and the page does not say so:\n- E1 /);
  assert.deepEqual(against("E1 goes, at his word. The gate is 36% of it.", { ways: [way, better] }), []);
});
