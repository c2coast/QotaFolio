// A release is made by two commands, ship.sh and the go.sh it writes, and the lane refuses what would
// break the second release: a version with no notes, a tree that is not a commit, a build the public
// feed already has, and a tag that is not the commit that was built. The rule runs the lane's own script
// on a scratch tree in the temporary folder, with a bare repository for origin, a feed that is a file, and
// a `gh` that only writes down what it was asked. It reaches no network, makes no tag in this repository and
// reads no Keychain. The expected values are worked out by hand from the lane's words.
import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { chmodSync, cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { files, read, report } from "./tree.mjs";

const NOTES = /^docs\/release\/notes\/(\d+\.\d+\.\d+)\.md$/;
const notes = files.filter((p) => p.startsWith("docs/release/notes/"));
report(
  "the release notes, one plain file for each version",
  notes.length,
  notes.flatMap((p) => {
    const text = read(p);
    if (!NOTES.test(p)) return [`${p}:1 is not named <version>.md. Name it by the version it is for, such as 1.14.0.md.`];
    if (!text.trim()) return [`${p}:1 is empty. Say in two or three plain sentences what the version brings a person.`];
    if (/^#|\{\{/m.test(text)) return [`${p}:1 holds a heading or a placeholder. The notes are the words a person reads, as written.`];
    if (text.length > 900) return [`${p}:1 is ${text.length} characters. A person reads it in a small window: say less.`];
    return [];
  }),
);

const git = (cwd, ...args) =>
  execFileSync("git", args, { cwd, encoding: "utf8", env: { ...process.env, GIT_AUTHOR_NAME: "t", GIT_AUTHOR_EMAIL: "t@t", GIT_COMMITTER_NAME: "t", GIT_COMMITTER_EMAIL: "t@t" } }).trim();

// A scratch tree holding the lane as it is, version 1.14.0 build 240, committed on main, with origin a bare repository
// in the same folder, the public feed at build 230 and the output of an archive in place.
function scratch({ withNotes = true } = {}) {
  const dir = mkdtempSync(join(tmpdir(), "qf-release-rule-"));
  const tree = join(dir, "tree");
  mkdirSync(join(tree, "tools/release"), { recursive: true });
  mkdirSync(join(tree, "docs/release/notes"), { recursive: true });
  for (const f of ["ship.sh", "publish.sh", "no-stage.sh", "plugin-copy.sh"]) cpSync(new URL(`../tools/release/${f}`, import.meta.url), join(tree, "tools/release", f));
  cpSync(new URL("../docs/release/RELEASE-PAGE.md", import.meta.url), join(tree, "docs/release/RELEASE-PAGE.md"));
  writeFileSync(join(tree, "project.yml"), 'settings:\n  MARKETING_VERSION: "1.14.0"\n  CURRENT_PROJECT_VERSION: "240"\n');
  if (withNotes) writeFileSync(join(tree, "docs/release/notes/1.14.0.md"), "Updates now arrive by themselves.\n");
  git(dir, "init", "-q", "--bare", "remote.git");
  writeFileSync(join(tree, ".gitignore"), ".artifacts/\n");
  git(tree, "init", "-q", "-b", "main");
  git(tree, "remote", "add", "origin", join(dir, "remote.git"));
  git(tree, "add", "-A");
  git(tree, "commit", "-q", "-m", "release 1.14.0");
  const out = join(tree, ".artifacts/release/1.14.0-240");
  mkdirSync(join(out, "QotaFolio.xcarchive/dSYMs"), { recursive: true });
  writeFileSync(join(out, "QotaFolio.xcarchive/dSYMs/a"), "a");
  writeFileSync(join(out, "QotaFolio-1.14.0.zip"), "zip");
  writeFileSync(join(out, "appcast.xml"), "<rss/>");
  writeFileSync(join(out, "commit"), `${git(tree, "rev-parse", "HEAD")}\n`);
  writeFileSync(join(dir, "feed.xml"), "<item><sparkle:version>230</sparkle:version></item>");
  writeFileSync(
    join(dir, "ship.env"),
    ["KEY_PATH=x", "KEY_ID=x", "ISSUER=x", "TEAM=x", "SPARKLE_ACCOUNT=x", "REPO_SLUG=scratch/QotaFolio", `FEED_URL=file://${join(dir, "feed.xml")}`].join("\n"),
  );
  mkdirSync(join(dir, "bin"));
  writeFileSync(join(dir, "bin/gh"), `#!/bin/bash\necho "$*" >> "${dir}/gh.log"\n[ "$1 $2" = "release view" ] && exit 1\nexit 0\n`);
  chmodSync(join(dir, "bin/gh"), 0o755);
  const env = { ...process.env, HOME: dir, QOTAFOLIO_SHIP_ENV: join(dir, "ship.env"), PATH: `${join(dir, "bin")}:${process.env.PATH}` };
  const lane = (...args) => spawnSync("bash", [join(tree, "tools/release/ship.sh"), ...args], { env, encoding: "utf8" });
  const go = () => spawnSync("bash", [join(out, "go.sh")], { env, encoding: "utf8", cwd: tree });
  return { dir, tree, out, lane, go };
}

test("a version with no notes file cannot be released", () => {
  const { lane, out } = scratch({ withNotes: false });
  for (const step of ["preflight", "notes", "appcast"]) {
    const r = lane(step);
    assert.equal(r.status, 1, step);
    assert.match(r.stderr, /FAIL: version 1\.14\.0 has no release notes: write docs\/release\/notes\/1\.14\.0\.md/, step);
  }
  assert.equal(existsSync(join(out, "notes.md")), false);
});

test("the preflight passes for a clean commit whose build is above the feed's, and refuses the rest", () => {
  const { lane, tree, dir } = scratch();
  assert.equal(lane("preflight").status, 0);

  writeFileSync(join(dir, "feed.xml"), "<item><sparkle:version>240</sparkle:version></item>");
  assert.match(lane("preflight").stderr, /feed already offers build 240/);
  writeFileSync(join(dir, "feed.xml"), "<item><sparkle:version>230</sparkle:version></item>");

  writeFileSync(join(tree, "stray"), "x");
  assert.match(lane("preflight").stderr, /uncommitted changes/);
});

test("the notes step puts this version's notes, and nothing else, into the update's notes and the release page", () => {
  const { lane, out } = scratch();
  assert.equal(lane("notes").status, 0);
  assert.equal(readFileSync(join(out, "notes.md"), "utf8"), "Updates now arrive by themselves.\n");
  const page = readFileSync(join(out, "release-page.md"), "utf8");
  assert.match(page, /Updates now arrive by themselves\./);
  assert.match(page, /QotaFolio-1\.14\.0\.zip/);
  assert.doesNotMatch(page, /\{\{/);
  assert.doesNotMatch(page, /1\.0\.0/);
});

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

test("verify reads the shipped app's update settings: the feed, the key, hourly checks and automatic installs", () => {
  const { dir, tree } = scratch();
  const plist = (name, values) => {
    const app = join(dir, name);
    mkdirSync(join(app, "Contents"), { recursive: true });
    for (const [key, type, value] of values) execFileSync("/usr/libexec/PlistBuddy", ["-c", `Add :${key} ${type} ${value}`, join(app, "Contents/Info.plist")]);
    return app;
  };
  mkdirSync(join(tree, "Sources"));
  execFileSync("/usr/libexec/PlistBuddy", ["-c", "Add :SUPublicEDKey string KEY", join(tree, "Sources/Info.plist")]);
  const decided = [
    ["SUFeedURL", "string", "https://github.com/scratch/QotaFolio/releases/latest/download/appcast.xml"],
    ["SUPublicEDKey", "string", "KEY"],
    ["SUScheduledCheckInterval", "integer", "3600"],
    ["SUAutomaticallyUpdate", "bool", "true"],
    ["SUEnableAutomaticChecks", "bool", "true"],
  ];
  const verify = (app) =>
    spawnSync("bash", ["-c", `. "$1" && verify_updates "$2"`, "_", join(tree, "tools/release/ship.sh"), app], {
      encoding: "utf8",
      env: { ...process.env, HOME: dir, QOTAFOLIO_SHIP_ENV: join(dir, "ship.env") },
    });
  const good = verify(plist("good.app", decided));
  assert.equal(good.status, 0, good.stderr);
  const wrong = (key, value) => decided.map((row) => (row[0] === key ? [key, row[1], value] : row));
  assert.match(verify(plist("daily.app", wrong("SUScheduledCheckInterval", "86400"))).stderr, /does not check for updates every hour/);
  assert.match(verify(plist("asking.app", wrong("SUAutomaticallyUpdate", "false"))).stderr, /does not install updates by itself/);
  assert.match(verify(plist("elsewhere.app", wrong("SUFeedURL", "https://example.com/appcast.xml"))).stderr, /SUFeedURL is not/);
});
