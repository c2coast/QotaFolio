// The book of better ways, and what else would do a job, on a drawing that calls for two of them.
import assert from "node:assert/strict";
import { test } from "node:test";
import { better, instead, page } from "../board/better.mjs";
import { read } from "./tree.mjs";

const BOOK = JSON.parse(read("board/better.json"));
const drawing = {
  ends: [{ id: "E1", what: "the names in order", known: "read them" }], open: [],
  jobs: [
    { id: "J1", does: "put the names in order", kind: "make", for: ["E1"], needs: ["J2"], times: { n: 1 }, steps: 20, exact: "sort names.txt", from: { at: "S1:1" } },
    { id: "J2", does: "find the names", kind: "find", for: ["J1"], needs: [], times: { n: 1 }, steps: 20, exact: null, from: { at: "S1:2" } },
    { id: "J3", does: "look at the order", kind: "check", for: ["E1"], needs: ["J1"], times: { n: 1 }, steps: 1, exact: null },
  ],
  crew: [{ id: "C1", jobs: ["J1"], by: "subagent", model: "opus", effort: "high", count: 1, after: ["C2"] }, { id: "C2", jobs: ["J2"], by: "subagent", model: "opus", effort: "high", count: 1, after: [] }, { id: "C3", jobs: ["J3"], by: "session", count: 1, after: ["C1"] }],
};

test("a way is called for where its sign stands, and each comes with what it gave and where", () => {
  const at = Object.fromEntries(better(drawing).map((w) => [w.id, w.at]));
  assert.deepEqual(at["program-does-it"], ["J1"]);       // an agent is given what sort does
  assert.deepEqual(at["cheap-for-looking"], ["C2"]);     // the strongest model only looks
  assert.ok(!("first-of-many" in at) && !("settle-first" in at));
  assert.match(page(better(drawing)), /- \*\*program-does-it\*\*, at J1\. /);
});

test("every way of the book has an id of its own", () => assert.equal(new Set(BOOK.map((w) => w.id)).size, BOOK.length));

test("what else would do it is asked of a kind of job that takes a twentieth or more", () => {
  const text = instead(drawing, { jobs: { J1: { units: 60 }, J2: { units: 37 }, J3: { units: 3 } } });
  assert.match(text, /\n- \*\*make, 60%\*\* \(J1\)\..*\n- \*\*find, 37%\*\* \(J2\)\./);
  assert.doesNotMatch(text, /\*\*check/);
});

test("no way says dollars", () => {
  for (const file of ["better.json", "instead.json"]) assert.doesNotMatch(read(`board/${file}`), /\$|\bdollars?\b/i);
});
