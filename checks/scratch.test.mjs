// A run of the tests, of the checks or of a tool leaves nothing of its own in the Mac's temporary folder. On 31 December
// 2026 the disk ran full for ten minutes, and the owner's app lost sixteen records: each test and each check had made a
// folder of its own there, most had left it, and three lines of work made 12 GB of them in a day.
//
// So one place makes such a folder and removes it: checks/scratch.mjs for the checks, kit/tests/Scratch.swift for the
// Swift tests and tools, tools/scratch.py for the scripts. The tests here hold the first and the last.
//
// This file also sweeps, because every run of the checks runs it: what a killed run left goes once it is three hours old.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, readdirSync, utimesSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { HOURS, scratch, sweep } from "./scratch.mjs";

const SCRIPT = "tools/scratch.py";

// The leavings of before: what the tests, the checks and the tools left under names of their own until 31 December 2026,
// 12 GB of them, by those names whole. The three hours hold for them too, because a worktree that has not taken this in
// still makes them. BEFORE, its sweep and its test can go on 14 January 2027, when no worktree is that old.
const ID = "[0-9A-F]{8}(?:-[0-9A-F]{4}){3}-[0-9A-F]{12}";
const BEFORE = [
  [tmpdir(), new RegExp(
    `^(?:(?:recorder-tests|CommandLinkTests|ClaudeCodeLinkTests|UninstallPlacesTests|app-identity|sign-in|reconnect|qf-views|qf-signin-places)-${ID}` +
      `|deck-page-${ID}\\.bundle|qf-(?:release-rule|change-rule|no-stage)-[A-Za-z0-9]{6})$`,
  )],
  ["/tmp", /^(?:qf-standin-(?:cast|room|roomtool|six|team|usagetool)-\d+\.\d+\.\d+-[a-z0-9_]{8}|qf-start\.[A-Za-z0-9]{6})$/],
];

for (const folder of new Set([tmpdir(), "/tmp"])) sweep(folder);
for (const [folder, names] of BEFORE) sweep(folder, (name) => names.test(name));

// Folders as runs left them, by name, with how many hours ago each was last changed.
function left(hours) {
  const folder = scratch("sweep");
  for (const [name, ago] of Object.entries(hours)) {
    mkdirSync(join(folder, name, "store"), { recursive: true });
    writeFileSync(join(folder, name, "store/history.sqlite"), "a page");
    const then = Date.now() / 1000 - ago * 3600;
    utimesSync(join(folder, name), then, then);
  }
  return folder;
}
const RUNS = { "qf-run.killed": 3.1, "qf-run.at-work": 2.9, "qf-scratch-of-a-person": 30 };

test("a sweep takes a run's folder of more than three hours ago, whole, and leaves a younger one and any other name", () => {
  assert.equal(HOURS, 3);
  const folder = left(RUNS);
  assert.equal(sweep(folder), 1);
  assert.deepEqual(readdirSync(folder).sort(), ["qf-run.at-work", "qf-scratch-of-a-person"]);
  assert.ok(existsSync(join(folder, "qf-run.at-work/store/history.sqlite")));
});

test("the scripts' place sweeps the same way, and gives a shell a folder that stays until the shell removes it", () => {
  const folder = left(RUNS);
  const made = execFileSync("/usr/bin/python3", ["-I", fileURLToPath(new URL(`../${SCRIPT}`, import.meta.url)), "start", folder], { encoding: "utf8" }).trim();
  assert.match(made, /\/qf-run\.start\.[a-z0-9_]{8}$/);
  assert.deepEqual(readdirSync(folder).sort(), ["qf-run.at-work", made.slice(folder.length + 1), "qf-scratch-of-a-person"].sort());
});

test("a Python script's folder goes when the script ends, also by an error, and one it keeps stays", () => {
  const folder = left({}), place = fileURLToPath(new URL(`../${SCRIPT}`, import.meta.url));
  const script = `import runpy, sys\nfolder = runpy.run_path(sys.argv[1])["folder"]\nopen(folder("goes", parent=sys.argv[2]) + "/a", "w").write("a")\nfolder("kept", keep=True, parent=sys.argv[2])\nraise SystemExit(3)`;
  assert.throws(() => execFileSync("/usr/bin/python3", ["-I", "-c", script, place, folder]), { status: 3 });
  assert.match(readdirSync(folder).join(), /^qf-run\.kept\.[a-z0-9_]{8}$/);
});

test("a leaving of before is known by its whole name", () => {
  const [[, ours], [, scripts]] = BEFORE, id = "0D1E2F3A-0000-4000-8000-00000000000A";
  for (const name of [`recorder-tests-${id}`, `deck-page-${id}.bundle`, `qf-views-${id}`, "qf-release-rule-aB3xY9"]) assert.match(name, ours);
  for (const name of [`hub-${id}`, id, `recorder-tests-${id}.txt`, "recorder-tests-notes", "qf-views", "qf-release-rule-notes-of-mine", "TemporaryDirectory.aB3xY9"]) assert.doesNotMatch(name, ours);
  for (const name of ["qf-standin-six-2.1.332-19prbw_g", "qf-start.aB3xY9"]) assert.match(name, scripts);
  for (const name of ["qf-standin-builds", "qf-standin-six", "qf-start", "qf-screens-pylib"]) assert.doesNotMatch(name, scripts);
});
