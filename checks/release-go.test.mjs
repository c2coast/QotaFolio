// go.sh, which the lane's draft step writes: the tag at the commit that was built, and the publishing calls, run on the
// lane's scratch tree with a bare repository for origin and a `gh` that writes down what it was asked and keeps one
// release's state. The rest of the lane is release.test.mjs.
import assert from "node:assert/strict";
import { readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";
import { git, scratch } from "./release-lane.mjs";

test("go.sh makes the tag at the commit that was built, and publishes the release as the latest", () => {
  const { lane, go, tree, dir, out } = scratch();
  writeFileSync(join(out, "release-page.md"), "page");
  const built = git(tree, "rev-parse", "HEAD");
  assert.equal(lane("draft").status, 0);
  // Main moves on after the archive, on origin and not in this checkout: the tag stays on the commit that was built.
  git(tree, "commit", "-q", "--allow-empty", "-m", "a later landing");
  git(tree, "push", "-q", "origin", "main");
  git(tree, "reset", "-q", "--hard", built);
  assert.equal(go().status, 0);
  assert.equal(git(tree, "rev-parse", "v1.14.0^{commit}"), built);
  assert.equal(git(tree, "cat-file", "-t", "v1.14.0"), "tag");
  assert.equal(git(join(dir, "remote.git"), "rev-parse", "v1.14.0^{commit}"), built);
  const calls = readFileSync(join(dir, "gh.log"), "utf8").split("\n").filter(Boolean);
  assert.match(calls.at(-2), /^release create v1\.14\.0 .*--draft --verify-tag/);
  assert.match(calls.at(-1), /^release edit v1\.14\.0 .*--notes-file \S+release-page\.md --draft=false --latest$/);
  // Run again, it refuses a release that is already published.
  const again = go();
  assert.equal(again.status, 1);
  assert.match(again.stdout, /v1\.14\.0 is already published/);
});

test("go.sh run again after it stopped halfway finishes the same draft, and sets its text and its files again", () => {
  const { lane, go, dir, out } = scratch();
  writeFileSync(join(out, "release-page.md"), "page");
  assert.equal(lane("draft").status, 0);
  writeFileSync(join(dir, "fail-edit"), "");
  assert.notEqual(go().status, 0);
  rmSync(join(dir, "fail-edit"));
  assert.equal(go().status, 0);
  const calls = readFileSync(join(dir, "gh.log"), "utf8").split("\n").filter(Boolean);
  assert.equal(calls.filter((c) => c.startsWith("release create")).length, 1);
  assert.match(calls.at(-2), /^release upload v1\.14\.0 .*--clobber /);
  assert.match(calls.at(-1), /^release edit v1\.14\.0 .*--notes-file \S+release-page\.md --draft=false --latest$/);
});

test("go.sh refuses a commit that is not on origin's main and a tag that names another commit", () => {
  const { lane, go, tree, out } = scratch();
  writeFileSync(join(out, "release-page.md"), "page");
  assert.equal(lane("draft").status, 0);
  git(tree, "commit", "-q", "--allow-empty", "-m", "another");
  git(tree, "push", "-q", "origin", "main");
  git(tree, "tag", "v1.14.0"); // a tag made by hand, on the later commit
  const r = go();
  assert.equal(r.status, 1);
  assert.match(r.stdout, /v1\.14\.0 already names another commit/);
  git(tree, "tag", "-d", "v1.14.0");

  // A commit built and never landed: go.sh for it refuses.
  git(tree, "commit", "-q", "--allow-empty", "-m", "never landed");
  writeFileSync(join(out, "commit"), `${git(tree, "rev-parse", "HEAD")}\n`);
  assert.equal(lane("draft").status, 0);
  assert.match(go().stdout, /is not on origin's main/);
});

test("the draft refuses when HEAD is not the commit that was archived", () => {
  const { lane, tree, out } = scratch();
  writeFileSync(join(out, "release-page.md"), "page");
  git(tree, "commit", "-q", "--allow-empty", "-m", "after the archive");
  const r = lane("draft");
  assert.equal(r.status, 1);
  assert.match(r.stderr, /HEAD is no longer the commit that was archived/);
  assert.equal(readdirSync(out).includes("go.sh"), false);
});
