// What every rule reads, and how a rule reports.
//
// A rule is a node test in this folder, a file <name>.test.mjs, and make check runs them all. A wall is a rule about the
// Swift of one folder or one file, and a new wall is a row of walls.mjs or of a walls-*.mjs beside it. A rule arrives with
// the code that it fences. See it red once before it lands: run make check on code that breaks the rule, and read the
// breach.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { test } from "node:test";

const root = new URL("../", import.meta.url);

// The files git would commit, tracked or new, by their path from the repository's root, without .claude/,
// the sessions' own tooling. The app is built of them all, the old tree included.
export const appFiles = execFileSync("git", ["ls-files", "-z", "--cached", "--others", "--exclude-standard"], { cwd: root })
  .toString()
  .split("\0")
  .filter((p) => p && !p.startsWith(".claude/") && !p.includes("/.claude/"))
  .filter((p) => existsSync(new URL(p, root)));

// The new tree's files. No rule reads Sources/, the old tree, but the rules of what the whole app does.
export const files = appFiles.filter((p) => !p.startsWith("Sources/"));

// A fixture or a recording: data copied from the world, which no person writes by hand.
export const DATA = /(^|\/)(fixtures|recordings)\//;

export const read =(path) => readFileSync(new URL(path, root), "utf8");

// The line, counted from 1, that holds the character at this index.
export const lineAt = (text, index) => text.slice(0, index).split("\n").length;

// Each breach is a test of its own, titled "file:line message", because the landing check prints only the
// titles of the tests that fail. A rule with no breach is one passing test that says how many files it read.
export function report(rule, count, breaches) {
  if (breaches.length === 0) test(`${rule} holds over ${count} files`, () => {});
  for (const breach of breaches) test(breach, () => assert.fail(breach));
}
