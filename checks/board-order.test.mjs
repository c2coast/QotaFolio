// What the files of the jobs prove about their order, on jobs whose order is worked out by hand.
import assert from "node:assert/strict";
import { test } from "node:test";
import { order } from "../board/order.mjs";

test("a use before its making, two hands in one file, and a ring are each named with the jobs in them", () => {
  const seen = order([
    { id: "A", writes: ["out/map.json"] },
    { id: "B", reads: ["out/"] },                                 // reads what A writes, and does not wait for it
    { id: "C", writes: ["book.md"], needs: ["A"] },
    { id: "D", writes: ["book.md"], needs: ["A"] },               // the same page as C, and neither waits for the other
    { id: "E", needs: ["G"] }, { id: "F", needs: ["E"] }, { id: "G", needs: ["F"] },
  ], { there: (path) => path !== "out/map.json" });
  assert.deepEqual(seen.hidden, [{ job: "B", uses: ["out/map.json"], of: "A", sure: true }]);
  assert.deepEqual(seen.hands, [{ jobs: ["C", "D"], files: ["book.md"] }]);
  assert.deepEqual(seen.backward, []);
  assert.deepEqual(seen.loops.map((l) => [...l.jobs].sort()), [["E", "F", "G"]]);
  assert.equal(seen.loops[0].tear.frees, 2);                      // any one need out of a ring of three leaves no ring, so two come free
});

test("a job that waits for the one it reads from is in order, and one that is waited for by it is not", () => {
  const made = { id: "A", writes: ["x"] };
  assert.deepEqual(order([made, { id: "B", reads: ["x"], needs: ["A"] }]).hidden, []);
  const ring = order([{ ...made, needs: ["B"] }, { id: "B", reads: ["x"] }], { there: () => false });
  assert.deepEqual(ring.backward.map((b) => [b.job, b.of]), [["B", "A"]]);
});
