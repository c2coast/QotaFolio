// A release is made by two commands, ship.sh and the go.sh it writes, and the lane refuses what would
// break the second release: a version with no notes, a tree that is not a commit, a build the public
// feed already has, and an export whose update settings are not the ones decided. The rule runs the lane's own
// script on the scratch tree of release-lane.mjs, with a feed that is a file. It reaches no network and reads no
// Keychain. go.sh, its tag and its publishing calls are release-go.test.mjs. The expected values are worked out by
// hand from the lane's words.
import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";
import { scratch } from "./release-lane.mjs";
import { files, read, report } from "./tree.mjs";

const NOTES = /^docs\/release\/notes\/(\d+\.\d+\.\d+)\.md$/;
const notes = files.filter((p) => p.startsWith("docs/release/notes/"));
report(
  "the release notes, one plain file for each version",
  notes.length,
  notes.flatMap((p) => {
    const text = read(p);
    if (!NOTES.test(p)) return [`${p}:1 is not named <version>.md. Name it by the version it is for, such as 1.14.0.md.`];
    if (!text.trim()) return [`${p}:1 is empty. Say in a short plain paragraph what the version brings a person.`];
    if (/^#|\{\{/m.test(text)) return [`${p}:1 holds a heading or a placeholder. The notes are the words a person reads, as written.`];
    if (text.length > 900) return [`${p}:1 is ${text.length} characters. A person reads it in a small window: say less.`];
    return [];
  }),
);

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
  // The archive records the commit that go.sh tags, so it refuses the same tree when it is run on its own.
  const archive = lane("archive");
  assert.equal(archive.status, 1);
  assert.match(archive.stderr, /uncommitted changes/);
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
