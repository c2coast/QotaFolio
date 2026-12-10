// The transcript's fit: which units it shows in its space and how each is cut. Every letter is one wide and every
// line is 10 high, so each answer is counted by hand. A prose line is planned 4 narrower than the space (0.4 of 10),
// and an action's verb is followed by 6 (0.6 of 10), its result preceded by 7 and its count by 5.
import assert from "node:assert/strict";
import { test } from "node:test";
import { fitFiles, planAction, planTranscript } from "../deck/transcript.js";

const measure = (text) => text.length;
const ctx = (width, height) => ({ z: { sl: 10, sf: 10, af: 10 }, fonts: {}, width, height, measureOf: () => measure });
const prose = (sentences, newest = false) => ({ kind: "prose", sentences, newest });
const action = (verb, object, extra = {}) => ({ kind: "action", verb, object, count: 1, failed: false, running: false, ...extra });
const shape = (plan) => plan.items.map((item) => [item.kind, item.lines, item.text ?? item.object, ...(item.cut ? ["cut"] : [])]);

test("the transcript keeps whole units from the newest back while they fit", () => {
  // Four lines. The newest prose is 37 letters: "Alpha beta gamma delta." is 23 of the 26 planned, "Epsilon zeta." the next line.
  const units = [prose(["Too old to show."]), prose(["One two three."]), action("Read", { path: "a.ts" }), prose(["Alpha beta gamma delta.", "Epsilon zeta."], true)];
  assert.deepEqual(shape(planTranscript(units, ctx(30, 40))), [
    ["prose", 1, "One two three."],
    ["action", 1, "a.ts"],
    ["prose", 2, "Alpha beta gamma delta. Epsilon zeta."],
  ]);
});

test("a block that does not fit keeps its last sentences that do, and nothing older shows above it", () => {
  // Two lines of 16 planned. "Short one. Last." is 16, one line; with the first sentence it takes three.
  const units = [action("Read", { path: "a.ts" }), prose(["A long first sentence goes here.", "Short one.", "Last."], true)];
  assert.deepEqual(shape(planTranscript(units, ctx(20, 20))), [["prose", 1, "Short one. Last."]]);
});

test("only one sentence taller than the whole space is cut", () => {
  const long = "This one sentence is far too long to sit in two short lines.";
  assert.deepEqual(shape(planTranscript([prose([long], true)], ctx(20, 20))), [["prose", 2, long, "cut"]]);
});

test("the newest action wraps under its hanging verb when its words do not fit one line", () => {
  // One line has 30 - 7 - 2 = 21 for 25 letters. Wrapped, 30 - 7 - 7 = 16 a line: "run the whole", then "suite twice".
  const plan = planTranscript([action("$", { text: "run the whole suite twice" })], ctx(30, 30));
  assert.deepEqual(plan.items.map((item) => [item.lines, item.object, item.hang, item.wrap]), [[2, "run the whole suite twice", 7, true]]);
});

test("an older action keeps one line, cut at its end", () => {
  const units = [action("$", { text: "run the whole suite twice" }), prose(["Done."], true)];
  assert.deepEqual(shape(planTranscript(units, ctx(30, 30))), [["action", 1, "run the whole suite…", "cut"], ["prose", 1, "Done."]]);
});

test("a failed result stays and the object gives way; any other result goes first", () => {
  // "$ " is 7, so 30 - 7 - 2 = 21, less 7 and "exit 1": 8 for "npm run build".
  const failed = planAction(action("$", { command: "npm run build" }, { result: "exit 1", failed: true }), 30, measure, 10);
  assert.deepEqual([failed.object, failed.result, failed.cut], ["npm run…", "exit 1", true]);
  // "Read " is 10, so 18 for "kit/room/Cards.swift" (20) and its result: the result goes, and the path is cut in the middle.
  const read = planAction(action("Read", { path: "kit/room/Cards.swift" }, { result: "288 lines" }), 30, measure, 10);
  assert.deepEqual([read.object, read.result], ["kit/room/…ds.swift", ""]);
});

test("file names that do not all fit name as many as fit and count the rest", () => {
  assert.equal(fitFiles(["a.ts", "b.ts", "c.ts", "d.ts", "e.ts"], 15, measure), "a.ts, b.ts +3");
  assert.equal(fitFiles(["a.ts", "b.ts"], 15, measure), "a.ts, b.ts");
});

test("the newest notice and a failure's reason take up to three lines, an older notice one", () => {
  const notice = { kind: "notice", text: "from lead: check the three providers and their sign-in flows", count: 1 };
  const reason = { kind: "failure", text: "API Error: Request rejected (429) and more words after it" };
  const plan = planTranscript([notice, reason], ctx(30, 50));
  // The reason is 57 letters, three lines of 26 planned; the notice keeps one line, cut at 28.
  assert.deepEqual(shape(plan), [["notice", 1, "from lead: check the three…", "cut"], ["failure", 3, reason.text]]);
});
