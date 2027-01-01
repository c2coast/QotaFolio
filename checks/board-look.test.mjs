// What the instruments see in a drawing, on one drawing with a fault for each of them.
import assert from "node:assert/strict";
import { test } from "node:test";
import { faults, look, lost } from "../board/look.mjs";

const job = (id, more) => ({ id, does: `does ${id}`, kind: "make", for: [], needs: [], reads: [], writes: [], times: { n: 1 }, steps: 10, exact: null, ...more });
const drawing = {
  name: "Six labels",
  ends: [{ id: "E1", what: "a label on each box", known: "read them" }, { id: "E2", what: "a list of the labels" }, { id: "E3", what: "a photograph" }],
  open: [{ id: "O1", question: "which colour", settledBy: null }],
  jobs: [
    job("J1", { does: "write the labels", for: ["E1"], needs: ["O1"], writes: ["labels.txt"], times: { n: 6 }, exact: "a loop over boxes.csv" }),
    job("J2", { does: "draw up the list", for: ["E2"], reads: ["labels.txt"], writes: ["list.txt"] }),
    job("J3", { does: "hold labels against boxes", kind: "check", for: ["E1"], needs: ["J1"] }),
    job("J4", { does: "tidy the shelf", kind: "find" }),
  ],
  crew: [{ id: "C1", jobs: ["J1"], by: "subagent", count: 6 }, { id: "C2", jobs: ["J2", "J3", "J4"], by: "session", count: 1 }],
};

test("each fault of the drawing is seen once, at the parts that hold it", () => {
  const seen = look(drawing).map((f) => `${f.machine} ${f.at.join(" ")}`).sort();
  assert.deepEqual(seen, [
    "check E2",       // the list is made and nothing looks at it
    "check J3 J1",    // six labels, and nobody looks before all six are written
    "crowd C1",       // six alike at once, and none goes first
    "exact J1",
    "idle J4",        // it serves no end
    "nobody E3",      // no job takes the photograph
    "open O1",
    "order J1 J2",    // the list reads the labels and does not wait for them
  ]);
  const open = look(drawing).find((f) => f.machine === "open");
  assert.match(open.saw, /^O1 \(which colour\) is undecided and no job settles it\. 2 jobs hang on the answer, 1 of them making something: J1, J3\.$/);
  assert.equal(open.share, 70 / 90);   // 6 times 10 steps of J1, and 10 of J3, of the 90 in all
});

test("another way that gives up an end, or its check, says so", () => {
  const other = { ...drawing, ends: drawing.ends.slice(0, 2), jobs: drawing.jobs.filter((j) => j.id !== "J3"), crew: [{ id: "C1", jobs: ["J1", "J2", "J4"], by: "session", count: 1 }] };
  assert.deepEqual(lost(drawing, other).map((g) => g.end.id), ["E1", "E3"]);
  assert.deepEqual(lost(drawing, drawing), []);
});

test("a drawing that does not hold together says each thing to put right", () => {
  const bad = { ends: [{ id: "E1", what: "x" }], jobs: [job("J1", { for: ["E9"], steps: undefined })], crew: [{ id: "C1", jobs: ["J2"], after: ["C7"] }] };
  assert.deepEqual(faults(bad), ["it has no name", "J1 names E9, which is not in the drawing", "J1 has no steps", "nobody of the crew does J1", "C1 does J2, which is no job", "C1 comes after C7, which is not in the crew"]);
  assert.deepEqual(faults(drawing), []);
});

test("an effort that there is none of is a fault of the drawing", () => {
  const wrong = { ...drawing, jobs: drawing.jobs.map((j) => (j.id === "J4" ? { ...j, stepsAt: "med" } : j)) };
  assert.deepEqual(faults(wrong), [...faults(drawing), "J4 has its steps counted at med, which is no effort: low, medium, high, xhigh, max"]);
});
