// go.sh, which the lane's draft step writes: the tag at the commit that was built, and the publishing calls, run on the
// lane's scratch tree with a bare repository for origin and a `gh` that only writes down what it was asked. The rest of
// the lane is release.test.mjs.
import assert from "node:assert/strict";
import { readFileSync, readdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";
import { git, scratch } from "./release-lane.mjs";

test("go.sh makes the tag at the commit that was built, and publishes the release as the latest", () => {
  const { lane, go, tree, dir, out } = scratch();
  writeFileSync(join(out, "release-page.md"), "page");
  const built = git(tree, "rev-parse", "HEAD");
  assert.equal(lane("draft").status, 0);
  // Main moves on after the archive: the tag stays on the commit that was built.
  git(tree, "commit", "-q", "--allow-empty", "-m", "a later landing");
  assert.equal(go().status, 0);
  assert.equal(git(tree, "rev-parse", "v1.14.0^{commit}"), built);
  assert.equal(git(tree, "cat-file", "-t", "v1.14.0"), "tag");
  assert.equal(git(join(dir, "remote.git"), "rev-parse", "v1.14.0^{commit}"), built);
  assert.equal(git(join(dir, "remote.git"), "rev-parse", "main"), git(tree, "rev-parse", "main"));
  const calls = readFileSync(join(dir, "gh.log"), "utf8").split("\n").filter(Boolean);
  assert.match(calls.at(-2), /^release create v1\.14\.0 .*--draft --verify-tag/);
  assert.match(calls.at(-1), /^release edit v1\.14\.0 .*--draft=false --latest$/);
  // Run again, it finishes the same release and makes no second tag.
  assert.equal(go().status, 0);
});

test("go.sh refuses a commit that is not on main and a tag that names another commit", () => {
  const { lane, go, tree, out } = scratch();
  writeFileSync(join(out, "release-page.md"), "page");
  assert.equal(lane("draft").status, 0);
  git(tree, "commit", "-q", "--allow-empty", "-m", "another");
  git(tree, "tag", "v1.14.0"); // a tag made by hand, on the later commit
  const r = go();
  assert.equal(r.status, 1);
  assert.match(r.stdout, /v1\.14\.0 already names another commit/);

  git(tree, "checkout", "-q", "-b", "other");
  assert.match(go().stdout, /not on main/);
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
