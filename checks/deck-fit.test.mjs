// Fitting text: lines and cuts. Every letter is one wide, so each answer is counted by hand.
import assert from "node:assert/strict";
import { test } from "node:test";
import { fitEnd, fitMiddle, lineCount } from "../deck/text/fit.js";

const measure = (text) => text.length;

test("a text that fits takes one line, and a space that does not fit starts the next", () => {
  assert.equal(lineCount("", 5, measure), 1);
  assert.equal(lineCount("aaa bbb ccc", 11, measure), 1);
  assert.equal(lineCount("aaa bbb ccc", 7, measure), 2); // "aaa bbb" is 7, "ccc" is the next line
  assert.equal(lineCount("aaa bbb ccc", 4, measure), 3);
});

test("a text at no width fits on no number of lines, so a card with no room yet never hangs the page", () => {
  // A Deck of 0 by 0, before its window has a size, plans cards of no width.
  assert.equal(lineCount("sonnet medium", 0, measure), Infinity);
  assert.equal(lineCount("sonnet medium", -12, measure), Infinity);
  assert.equal(lineCount("", 0, measure), Infinity);
});

test("a word wider than a line breaks inside the word", () => {
  assert.equal(lineCount("abcdefghij", 4, measure), 3); // 4 + 4 + 2
  assert.equal(lineCount("ab abcdefghij", 4, measure), 4); // "ab", then 4 + 4 + 2 from the second line
});

test("the cut at the end keeps a text that fits whole", () => {
  assert.equal(fitEnd("short", 10, measure), "short");
  assert.equal(fitEnd("exactly ten", 11, measure), "exactly ten");
});

test("the cut at the end puts an ellipsis in the last place", () => {
  assert.equal(fitEnd("hello world again", 12, measure), "hello world…");
  assert.equal(fitEnd("abc defghijkl", 8, measure), "abc def…");
});

test("the cut at the end backs up to a word when a word edge is near", () => {
  assert.equal(fitEnd("alpha beta gamma", 12, measure), "alpha beta…");
  assert.equal(fitEnd("abcdefgh ijklmnop", 12, measure), "abcdefgh…");
});

test("the cut in the middle keeps a text that fits whole", () => {
  assert.equal(fitMiddle("short", 10, measure), "short");
});

test("the cut in the middle keeps whole words at both ends, as many as fit", () => {
  assert.equal(fitMiddle("one two three four", 14, measure), "one…three four");
  assert.equal(fitMiddle("one two three four", 10, measure), "one…four");
  assert.equal(fitMiddle("one two three four", 8, measure), "one…four");
});

test("the cut in the middle, with no room for two words, keeps the start of the text", () => {
  assert.equal(fitMiddle("one two three four", 7, measure), "one tw…");
});

test("a single word is cut in the middle by letters at both ends", () => {
  assert.equal(fitMiddle("abcdefghij", 7, measure), "abc…hij");
});

test("with room for under five letters it keeps the first letters and an ellipsis", () => {
  assert.equal(fitMiddle("abcdefghij", 4, measure), "abc…");
});

test("a cut is never wider than the width", () => {
  for (const text of ["one two three four", "abcdefghij", "a b c d e f g h", "path/to/some/file.ts"]) {
    for (let width = 4; width < text.length; width++) {
      assert.ok(measure(fitEnd(text, width, measure)) <= width, `fitEnd ${text} ${width}`);
      assert.ok(measure(fitMiddle(text, width, measure)) <= width, `fitMiddle ${text} ${width}`);
    }
  }
});
