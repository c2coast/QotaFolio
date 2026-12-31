// The pattern of the present stands in most walls. One that misses a spelling hides a breach without a sound, and one that
// finds too much refuses a pure file, so it is held to cases worked by hand.
import assert from "node:assert/strict";
import { test } from "node:test";
import { present } from "./pure.mjs";

const found = (src) => [...src.matchAll(present)].length;

test("the end of a range written with no spaces, on a value named now, is not the present", () => {
  assert.equal(found("scroll.show(now.top...now.bottom)"), 0);
});

test("a .now at the end of a range written with spaces is the present", () => {
  assert.equal(found("let since = start ... .now"), 1);
});
