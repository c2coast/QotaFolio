// The count of Claude's tokens, where it can be known without the counter: a common word is one token, with the space before it.
import assert from "node:assert/strict";
import { test } from "node:test";
import { tokens } from "../board/tokens.mjs";

test("common words count one each, and nothing counts nothing", () => {
  assert.equal(tokens(""), 0);
  assert.equal(tokens("the"), 1);
  assert.equal(tokens("the man was in the house"), 6);
  assert.equal(tokens("the man was in the house\n\n"), 6);   // what stands empty at the end of a message is not counted
});

test("a character that no piece covers costs at most its bytes", () => {
  const rare = tokens("\u{1F9FF}");                          // four bytes of UTF-8
  assert.ok(rare >= 1 && rare <= 4);
});
