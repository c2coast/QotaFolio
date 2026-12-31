// A run of the tests, of the checks or of a tool leaves nothing of its own in the Mac's temporary folder. On 31 December
// 2026 the disk ran full for ten minutes, and the owner's app lost sixteen records: each test and each check had made a
// folder of its own there, most had left it, and three lines of work made 12 GB of them in a day.
//
// So one place makes such a folder and removes it: checks/scratch.mjs for the checks, kit/tests/Scratch.swift for the
// Swift tests and tools, tools/scratch.py for the scripts. This rule refuses every other way in a test, a check, a tool
// and a script of the verify skill, and in a tool or a script a path under /tmp too. The words of a test may name one,
// because a test's data does. It reads no path that is put together while a script runs.
//
// It also sweeps, because every run of the checks runs it: what a killed run left goes once it is three hours old.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, readdirSync, utimesSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { breachesOver, toolSources, uncommented } from "./scripts.mjs";
import { HOURS, scratch, sweep } from "./scratch.mjs";
import { files, report } from "./tree.mjs";

const PLACES = ["checks/scratch.mjs", "kit/tests/Scratch.swift", "tools/scratch.py"];
const RULE = "checks/scratch.test.mjs";
const SCRIPT = "tools/scratch.py";

// The lines that stay, whole. None of them makes a folder that nobody removes.
const STAYS = [
  {
    path: "tools/standin",
    why: "it is a cache of builds, each downloaded once and checked at each use, or the folder that the session is told to use and what the tool removes from it",
    lines: [
      'BUILDS = "/tmp/qf-standin-builds"',
      '"TMPDIR": "/tmp", "TERM": "xterm-256color", "CLAUDE_CONFIG_DIR": cfg,',
      'shutil.rmtree(f"/tmp/claude-{os.getuid()}/" + re.sub(r"[^A-Za-z0-9]", "-", os.path.realpath(work)), ignore_errors=True)',
    ],
  },
  { path: "tools/screens", why: "it is a cache: the emulator is installed once and used by each run", lines: ['PYLIB = "/tmp/qf-screens-pylib"'] },
  { path: "tools/standin-record.py", why: "it is a word in a recording, and no folder is made there", lines: ['FIXED_CWD = "/private/tmp/qf-room-mod/work"'] },
  {
    path: "tools/views.swift",
    why: "it is where the pictures go when the caller names no folder: one folder, which he reads after the run and the next run writes over",
    lines: ['let folder = URL(filePath: arguments.dropFirst(sets == nil ? 0 : 2).first ?? NSTemporaryDirectory() + "qf-views")'],
  },
  {
    path: "tools/forecast-draw.swift",
    why: "it is where a picture goes when the caller names no file: one folder, which he reads after the run and the next run writes over",
    lines: ['?? FileManager.default.temporaryDirectory.appending(path: "forecast").appending(path: "\\(name).png")'],
  },
  {
    path: "tools/release/publish.sh",
    why: "the two files are Python's own, which are gone when the block ends",
    lines: ["import base64, subprocess, sys, tempfile", 'with tempfile.NamedTemporaryFile(suffix=".der") as key, tempfile.NamedTemporaryFile() as raw:'],
  },
];

const FIX = "It stays there when the run ends, and a day of them filled the Mac's disk. ";
const ASK = [
  [/\.mjs$/, `${FIX}Ask scratch("<name>") of checks/scratch.mjs, which removes it.`],
  [/\.swift$/, `${FIX}Ask Scratch.place("<name>") of kit/tests/Scratch.swift, which removes it, and give the file to the target in project.yml if it has none.`],
  [/./, `${FIX}Ask tools/scratch.py, whose head says how a script of Python and one of the shell do, and which removes it.`],
];
const MAKES = /\b(?:temporaryDirectory|NSTemporaryDirectory|itemReplacementDirectory|_CS_DARWIN_USER_TEMP_DIR|mk[ds]temps?(?:Sync)?|mktemp|tmpdir|tempfile|TMPDIR)\b/g;
const NAMES = /(?<![\w.}])(?:\/private)?\/tmp\b(?!\.)/g;

function found(path, text) {
  const code = uncommented(path, text), fix = ASK.find(([kind]) => kind.test(path))[1];
  return [MAKES, ...(toolSources.includes(path) ? [NAMES] : [])].flatMap((ways) =>
    [...code.matchAll(ways)].map((m) => ({ index: m.index, says: `holds ${m[0]}, a way to the Mac's temporary folder past the one place. ${fix}` })),
  );
}

const sources = [...files.filter((p) => /(^|\/)tests\/.*\.swift$/.test(p) || /^checks\/.*\.mjs$/.test(p)), ...toolSources]
  .filter((p) => !PLACES.includes(p) && p !== RULE);
report("one place that makes a temporary folder and removes it", sources.length, breachesOver(sources, found, STAYS, RULE, "STAYS"));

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

test("the rule finds each way to a temporary folder, and passes a comment and a test's words", () => {
  const ways = (path, line) => found(path, `${line}\n`).length;
  for (const [path, line] of [
    ["app/a/tests/A.swift", 'let folder = FileManager.default.temporaryDirectory.appending(path: "a")'], ["app/a/tests/A.swift", 'URL(filePath: NSTemporaryDirectory())'],
    ["checks/a.test.mjs", 'mkdtempSync(join(root, "a-"))'], ["checks/a.test.mjs", 'join(tmpdir(), "a")'], ["tools/screens", 'made = tempfile.mkdtemp()'.replace("tempfile.", "")],
    ["tools/tests/test-start.sh", 'scratch="$(mktemp -d)"'], ["tools/screens", 'OUT = "/tmp/qf-out"'], ["tools/standin", 'os.makedirs(f"/private/tmp/{name}")'], ["tools/tests/test-start.sh", 'cp a "$TMPDIR/a"'],
  ]) assert.equal(ways(path, line), 1, `${path}: ${line}`);
  for (const [path, line] of [
    ["app/a/tests/A.swift", '// not NSTemporaryDirectory()'], ["app/a/tests/A.swift", 'let cwd = "/tmp/hub-test"'], ["app/a/tests/A.swift", 'Scratch.place("a")'],
    ["tools/tests/test-start.sh", "# into /tmp/before"], ["tools/screens", 'open(f"{made}/tmp/a")'],
  ]) assert.equal(ways(path, line), 0, `${path}: ${line}`);
});
