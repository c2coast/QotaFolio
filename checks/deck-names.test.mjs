// The cut of a name. Every letter is one wide, so each cut is counted by hand.
import assert from "node:assert/strict";
import { test } from "node:test";
import { cutName } from "../deck/text/names.js";

const measure = (text) => text.length;

test("a name that fits is whole", () => {
  assert.equal(cutName({ text: "books fourth builder", rivals: [] }, 20, measure), "books fourth builder");
});

test("a name no other name looks like is cut in the middle at word edges", () => {
  assert.equal(cutName({ text: "books fourth builder", rivals: ["quality tester"] }, 13, measure), "books…builder");
});

test("two names that would cut the same each keep the word only they have", () => {
  // Both cut to "books…builder" at 13. "fourth" is only in the first name and "third" only in the second.
  // The first keeps "books fourth…" (13), the second "books third…" (12).
  const first = { text: "books fourth builder", rivals: ["books third builder"] };
  const second = { text: "books third builder", rivals: ["books fourth builder"] };
  assert.equal(cutName(first, 13, measure), "books fourth…");
  assert.equal(cutName(second, 13, measure), "books third…");
});

test("a rival that fits whole does not look the same, so the plain cut stays", () => {
  // At 19 the second name (19 wide) is whole, and the first is cut to "books…builder". The two differ.
  const first = { text: "books fourth builder", rivals: ["books third builder"] };
  assert.equal(cutName(first, 19, measure), "books…builder");
});

test("two equal names have no word of their own, so they keep the plain cut", () => {
  const twin = { text: "books fourth builder", rivals: ["books fourth builder"] };
  assert.equal(cutName(twin, 13, measure), "books…builder");
});
