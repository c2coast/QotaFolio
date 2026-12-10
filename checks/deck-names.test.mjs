// The cut of a name. Every letter is one wide, so each cut is counted by hand.
import assert from "node:assert/strict";
import { test } from "node:test";
import { cutName, sharedHead } from "../deck/text/names.js";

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

test("the words most names on the Deck start with are the head they share, when two names or more share it", () => {
  const all = ["Check", "the", "account", "list"];
  assert.equal(sharedHead(all, ["Check the alert rules", "Check the forecast", "Review the queue"]), 2);
  assert.equal(sharedHead(all, ["Check the alert rules", "Review the queue", "Port the client"]), 0); // one of three
  assert.equal(sharedHead(all, ["Check the forecast"]), 0); // one name is not a crowd
});

test("a name that must be cut drops the head it shares first", () => {
  const rivals = ["Check the alert rules", "Check the forecast", "Check the hub socket"];
  // "Check the account list" is 22. Without "Check the" it is "…account list", 13.
  assert.equal(cutName({ text: "Check the account list", rivals }, 14, measure), "…account list");
  assert.equal(cutName({ text: "Check the account list", rivals }, 22, measure), "Check the account list");
});

test("names that still look the same with their head dropped keep a word only they have", () => {
  // At 10 the three cut to "…sign-in…provider" and to each other; each keeps its own word.
  const names = ["Check the sign-in for the first provider", "Check the sign-in for the second provider", "Check the sign-in for the third provider"];
  const cuts = names.map((text) => cutName({ text, rivals: names.filter((n) => n !== text) }, 10, measure));
  assert.deepEqual(cuts, ["…first…", "…second…", "…third…"]);
});
