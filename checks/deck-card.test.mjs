// The plan of a card: its scale from its height, the form of its Gauge head from its width and the widest label on the
// Deck, and its live lines. Every letter is six wide in every face, so each answer is counted by hand from the scales of
// design/tokens.json: regular is px 10, ht 5, nl 14, gh 14, bt 5, bb 6, sl 15; small is px 9, ht 3, nl 13, bt 3, bb 4;
// micro is px 6, ht 1, nl 12, gh 10, bt 1, bb 1, sl 12. The line is 2 high, its gaps 7 and 5, and 1 above and below it
// under the head. "100%" is 24 wide and "office she…", the ten letters a name keeps beside the model, is 66.
import assert from "node:assert/strict";
import { test } from "node:test";
import { headOf, planCard, scaleFor } from "../deck/card.js";

const measureOf = () => (text) => text.length * 6;

test("a card takes its scale from its height", () => {
  assert.deepEqual([200, 150, 149, 76, 75, 52, 51, 30].map(scaleFor), ["roomy", "roomy", "regular", "regular", "small", "small", "tiny", "tiny"]);
});

test("a wide card holds the name and the model on one row, and the line and the percent on the next", () => {
  // Roomy, inner 300 - 22 = 278. "opus high" is 54: the name has 278 - 54 - 8 = 216. The line 278 - 24 - 7 = 247.
  // Head 6 + 15 + 15 = 36, body 150 - 36 - 6 - 8 = 100: six lines of 16, and 12 short of a seventh, so no borrowing.
  const plan = planCard(300, 150, { label: "opus high" }, measureOf);
  assert.deepEqual([plan.form, plan.scale, plan.nameWidth, plan.lineWidth, plan.bodyHeight, plan.lines], ["gauge", "roomy", 216, 247, 100, 6]);
});

test("where the name would keep fewer than ten letters, the model starts row two and the line lies between", () => {
  // Regular, inner 120. 120 - 54 - 8 = 58 is under 66, so the model moves down. Row two: 120 - 54 - 24 - 10 = 32, at
  // least 24, so the line stays between. Head 5 + 14 + 14 = 33, body 100 - 33 - 11 = 56: three lines of 15 and 4 short of
  // a fourth, which it takes from its padding, 2 from the top and 2 from the foot.
  const plan = planCard(140, 100, { label: "opus high" }, measureOf);
  assert.deepEqual([plan.form, plan.nameWidth, plan.lineWidth, plan.bodyHeight, plan.lines, plan.z.bt, plan.z.bb], ["gauge2", 120, 32, 60, 4, 3, 4]);
});

test("the form comes from the widest label on the Deck, so a card with a short label lines up with the rest", () => {
  // "sonnet medium" is 78: row two would leave the line 120 - 78 - 34 = 8, under 24, while 8 + 5 is room for the model
  // and the percent. So the line runs under the head, the full width, and the head grows by 2 + 1 + 1.
  const own = planCard(140, 100, { label: "opus high", reference: "sonnet medium" }, measureOf);
  assert.deepEqual([own.form, own.lineWidth, own.head, own.lines], ["gauge3", 120, 37, 3]);
});

test("where the model and the percent do not fit one row, the percent joins the name and the model takes a row", () => {
  // Inner 80: 80 - 78 - 34 + 5 is under 0. The name has 80 - 24 - 8 = 48. Head 5 + 14 + 4 + 14 = 37, three lines.
  const plan = planCard(100, 100, { label: "sonnet medium" }, measureOf);
  assert.deepEqual([plan.form, plan.scale, plan.nameWidth, plan.labelLines, plan.lines], ["gauge4", "regular", 48, 1, 3]);
});

test("a card narrower than its model and effort wraps them at their space, and takes the last scale for a live line", () => {
  // Small, inner 62: "sonnet medium" takes two rows. Head 3 + 13 + 4 + 26 = 46, body 60 - 46 - 7 = 7: no line.
  // Micro, inner 68: two rows too. Head 1 + 12 + 4 + 24 = 41, body 60 - 41 - 2 = 17: one line of 12.
  const plan = planCard(80, 60, { label: "sonnet medium" }, measureOf);
  assert.deepEqual([plan.form, plan.scale, plan.labelLines, plan.lines], ["gauge4", "micro", 2, 1]);
});

test("a state's word takes its room from the line", () => {
  // As the first wide card, less "Failed" and its gap, 36 + 5.
  const plan = planCard(300, 150, { label: "opus high", word: "Failed" }, measureOf);
  assert.equal(plan.lineWidth, 247 - 41);
});

test("the Deck plans every head for its widest label and for two digits at the least", () => {
  const card = (model, effort, percent) => ({ model, effort, context: percent === undefined ? undefined : { percent } });
  assert.deepEqual(headOf([card("opus", "high", 5), card("sonnet", "medium", 40), card("haiku")], measureOf), { reference: "sonnet medium", percent: "99%" });
  assert.deepEqual(headOf([card("opus", "high", 112)], measureOf), { reference: "opus high", percent: "999%" });
});
