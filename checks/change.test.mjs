// The page's rule and make proofs stand on what change.mjs reads. A mistake there passes a page that grew, or refuses
// main's own page, and nothing says why. So it is held to a scratch repository and to a page, both worked by hand.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { base, newSentence } from "./change.mjs";
import { git } from "./release-lane.mjs";

test("a branch that takes main in is judged from main's tip, while the merge is open and after it", () => {
  const tree = mkdtempSync(join(tmpdir(), "qf-change-rule-"));
  const commit = (file, text) => {
    writeFileSync(join(tree, file), text);
    git(tree, "add", "-A");
    git(tree, "commit", "-q", "-m", file);
    return git(tree, "rev-parse", "HEAD");
  };
  git(tree, "init", "-q", "-b", "main");
  const fork = commit("page", "One.");
  git(tree, "switch", "-q", "-c", "work");
  commit("card", "A card.");
  git(tree, "switch", "-q", "main");
  const tip = commit("page", "Two.");
  git(tree, "switch", "-q", "work");
  assert.equal(base(tree), fork);
  spawnSync("git", ["merge", "--no-commit", "main"], { cwd: tree }); // It says on stderr that it stopped, so not git().
  assert.equal(base(tree), tip);
  git(tree, "commit", "-q", "-m", "main taken in");
  assert.equal(base(tree), tip);
  rmSync(tree, { recursive: true });
});

test("a sentence may leave its paragraph, and a new or a reworded one is found at its line", () => {
  const page = "One. Two. Three.\n\n- **Four.** Five. Six.\n1. Seven. Eight.";
  assert.equal(newSentence(page, "One. Three.\n\n- **Four.** Six.\n1. Eight."), undefined);
  assert.equal(newSentence(page, "Two. Three.\n\n- Five. Six."), undefined);
  assert.equal(newSentence(page, "One. Two. Three.\n\n- **Four.** Five. Six. Nine."), 3);
  assert.equal(newSentence(page, "One. Two and more. Three."), 1);
});
