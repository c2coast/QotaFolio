// A run of the tests, of the checks or of a tool removes its scratch folder when it ends. A run that is killed leaves it, and
// so does a run of tools/standin that fails, whose logs a person then reads: the sweep below takes those later. On 31
// December 2026 the disk ran full for ten minutes, and the owner's app lost sixteen records: each test and each check had
// made a folder of its own in the Mac's temporary folder, most had left it, and three lines of work made 12 GB of them in a day.
//
// So one place makes such a folder and removes it: checks/scratch.mjs for the checks, kit/tests/Scratch.swift for the
// Swift tests and tools, tools/scratch.py for the scripts. This rule refuses every other way in a test, a check, a tool
// and a script of the verify skill, and in a tool or a script a path under /tmp, /var/tmp or /var/folders too. The words of
// a test may name one, because a test's data does. It reads no path that is put together while a script runs.
//
// It also sweeps, because every run of the checks runs it: a killed run's folder goes once its own date is more than a day
// old, and a folder under a name of before once that is more than three hours old.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { chmodSync, existsSync, lutimesSync, mkdirSync, readdirSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { basename, dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { breachesOver, toolSources, uncommented } from "./scripts.mjs";
import { isRun, scratch, sweep } from "./scratch.mjs";
import { files, read, report } from "./tree.mjs";

const PLACES = ["checks/scratch.mjs", "kit/tests/Scratch.swift", "tools/scratch.py"];
const RULE = "checks/scratch.test.mjs";
const SCRIPT = "tools/scratch.py";

// The lines that stay, whole. None of them makes a new folder at each run.
const STAYS = [
  {
    path: "tools/standin",
    why: "it is a cache of builds, each downloaded once and checked at each use, or the folder that the session is told to use",
    lines: [
      'BUILDS = "/tmp/qf-standin-builds"',
      '"TMPDIR": "/tmp", "TERM": "xterm-256color", "CLAUDE_CONFIG_DIR": cfg,',
    ],
  },
  { path: "tools/screens", why: "it is a cache: the emulator is installed once and used by each run", lines: ['PYLIB = "/tmp/qf-screens-pylib"'] },
  { path: "tools/standin-record.py", why: "it is a word in a recording, and no folder is made there", lines: ['FIXED_CWD = "/private/tmp/qf-room-mod/work"'] },
  {
    path: "tools/views.swift",
    why: "it is where the pictures go when the caller names no folder: one folder, which the caller reads after the run and the next run writes over",
    lines: ['let folder = URL(filePath: arguments.dropFirst(sets == nil ? 0 : 2).first ?? NSTemporaryDirectory() + "qf-views")'],
  },
  {
    path: "tools/forecast-draw.swift",
    why: "it is where a picture goes when the caller names no file: one folder, which the caller reads after the run and the next run writes over",
    lines: ['?? FileManager.default.temporaryDirectory.appending(path: "forecast").appending(path: "\\(name).png")'],
  },
  {
    path: "tools/release/publish.sh",
    why: "the two files are Python's own, which are gone when the block ends",
    lines: ["import base64, subprocess, sys, tempfile", 'with tempfile.NamedTemporaryFile(suffix=".der") as key, tempfile.NamedTemporaryFile() as raw:'],
  },
];

const WHY = "A folder made that way can outlive the run, and in one day such folders filled the Mac's disk.";
const ASK = [
  [/\.mjs$/, 'Ask scratch("<name>") of checks/scratch.mjs, which makes the folder and removes it.'],
  [/\.swift$/, 'Ask Scratch.place("<name>") of kit/tests/Scratch.swift for a path and make the folder there. List that file in the target\'s sources in project.yml if it is not there.'],
  [/./, "Ask tools/scratch.py for the folder. Its head shows the call from Python and from the shell, and a shell script also removes the folder in a trap."],
];
const STAY = "A line that makes no new folder at each run goes in STAYS of checks/scratch.test.mjs, with why.";
const MAKES = /\b(?:temporaryDirectory|NSTemporaryDirectory|itemReplacementDirectory|(?:_CS_)?DARWIN_USER_TEMP_DIR|mk[ds]temps?(?:Sync)?|mktemp|tmpdir|tempfile|TMPDIR)\b/g;
const NAMES = /(?<![\w.}])(?:\/private)?\/(?:tmp|var\/(?:tmp|folders))\b(?!\.)/g;

function found(path, text) {
  const code = uncommented(path, text), ask = ASK.find(([kind]) => kind.test(path))[1];
  return [MAKES, ...(toolSources.includes(path) ? [NAMES] : [])].flatMap((ways) =>
    [...code.matchAll(ways)].map((m) => ({ index: m.index, says: `holds ${m[0]}, which makes or names a temporary folder past the one place. ${WHY} ${ask} ${STAY}` })),
  );
}

const sources = [...files.filter((p) => /(^|\/)tests\/.*\.swift$/.test(p) || /^checks\/.*\.mjs$/.test(p)), ...toolSources]
  .filter((p) => !PLACES.includes(p) && p !== RULE);
report("one place that makes a temporary folder and removes it", sources.length, breachesOver(sources, found, STAYS, RULE, "STAYS"));

// The leavings of before: folders that the tests, the checks and the tools left under names of their own until 31 December
// 2026, 12 GB of them. These are the old names that had leavings and that no other program would use, and a folder goes only
// by its whole name. They go after three hours and not after a day, because a worktree that has not taken this in still
// makes them by the thousand, and a day's worth of those is the 12 GB again. BEFORE, its hours, its sweep and its test can
// go on 14 January 2027: by then, we expect, every worktree has taken this in.
const ID = "[0-9A-F]{8}(?:-[0-9A-F]{4}){3}-[0-9A-F]{12}";
const BEFORE = [
  [tmpdir(), new RegExp(
    `^(?:(?:recorder-tests|CommandLinkTests|ClaudeCodeLinkTests|UninstallPlacesTests|app-identity|qf-views|qf-signin-places)-${ID}` +
      `|deck-page-${ID}\\.bundle|qf-(?:release-rule|change-rule|no-stage)-[A-Za-z0-9]{6})$`,
  )],
  ["/tmp", /^(?:qf-standin-(?:cast|room|roomtool|six|team|usagetool)-\d+\.\d+\.\d+-[a-z0-9_]{8}|qf-start\.[A-Za-z0-9]{6})$/],
];
const BEFORE_HOURS = 3;

for (const folder of new Set([tmpdir(), "/tmp"])) sweep(folder);
for (const [folder, names] of BEFORE) sweep(folder, (name) => names.test(name), BEFORE_HOURS);

// What a sweep takes and leaves, for the three places alike. kit/tests/ScratchTests.swift asks Scratch.swift the same.
const TABLE = JSON.parse(read("checks/scratch-names.json"));
const PYTHON = fileURLToPath(new URL(`../${SCRIPT}`, import.meta.url));
const SWEEPS = {
  "the checks' place": sweep,
  "the scripts' place": (folder) => execFileSync("/usr/bin/python3", ["-I", "-c", 'import runpy, sys\nrunpy.run_path(sys.argv[1])["sweep"](sys.argv[2])', PYTHON, folder]),
};

// Sets the date of what stands at the path itself, a link's own too.
const age = (path, hours) => lutimesSync(path, Date.now() / 1000 - hours * 3600, Date.now() / 1000 - hours * 3600);
// A folder that holds folders of these names, each with a store in it, as runs left them so many hours ago.
function left(names, hours) {
  const folder = scratch("sweep");
  for (const name of names) {
    mkdirSync(join(folder, name, "store"), { recursive: true });
    writeFileSync(join(folder, name, "store/history.sqlite"), "a page");
    age(join(folder, name), hours);
  }
  return folder;
}

for (const [place, sweeps] of Object.entries(SWEEPS)) {
  test(`${place} takes a run's folder of more than a day ago, whole, and leaves a younger one and a folder of any other name`, () => {
    const old = left([...TABLE.runs, ...TABLE.others], TABLE.goes), young = left(TABLE.runs, TABLE.stays);
    sweeps(old);
    sweeps(young);
    assert.deepEqual(readdirSync(old).sort(), TABLE.others.toSorted());
    assert.deepEqual(readdirSync(young).sort(), TABLE.runs.toSorted());
    for (const name of TABLE.runs) assert.ok(existsSync(join(young, name, "store/history.sqlite")));
  });

  test(`${place} leaves a file and a link that have a run's name, at any age, and what the link leads to`, () => {
    const folder = left(["a-person's"], 1000), [file, link] = TABLE.runs;
    writeFileSync(join(folder, file), "a log");
    symlinkSync(join(folder, "a-person's"), join(folder, link));
    for (const name of [file, link]) age(join(folder, name), 1000);
    sweeps(folder);
    assert.deepEqual(readdirSync(folder).sort(), [file, link, "a-person's"].sort());
    assert.ok(existsSync(join(folder, "a-person's/store/history.sqlite")));
  });
}

test("the three places write one pattern and one day, and the checks' folder has a run's name", () => {
  const written = PLACES.map((path) => [read(path).match(/qf-run\\.*?\{8\}/)?.[0], Number(read(path).match(/\bhours = ([\d.]+)/i)?.[1])]);
  assert.ok(written[0][0] && written[0][1] === 24, `${PLACES[0]} writes ${written[0]}`);
  for (const place of written) assert.deepEqual(place, written[0]);
  assert.ok(isRun(basename(dirname(scratch("name")))));
});

test("the scripts' place gives a shell a folder that stays until the shell removes it, and refuses a word no sweep would know", () => {
  const folder = left([], 0), ask = (word) => execFileSync("/usr/bin/python3", ["-I", PYTHON, word, folder], { encoding: "utf8", stdio: "pipe" }).trim();
  const made = ask("start");
  assert.deepEqual(readdirSync(folder), [basename(made)]);
  assert.ok(basename(made).startsWith("qf-run.start.") && isRun(basename(made)), made);
  assert.throws(() => ask("Start-2"), /not a word of lower-case letters/);
});

test("a Python script's folder goes when the script ends, also by an error, and one it keeps stays", () => {
  const folder = left([], 0);
  const script = `import runpy, sys\nfolder = runpy.run_path(sys.argv[1])["folder"]\nopen(folder("goes", parent=sys.argv[2]) + "/a", "w").write("a")\nfolder("kept", keep=True, parent=sys.argv[2])\nraise SystemExit(3)`;
  assert.throws(() => execFileSync("/usr/bin/python3", ["-I", "-c", script, PYTHON, folder]), { status: 3 });
  const [kept, ...others] = readdirSync(folder);
  assert.ok(others.length === 0 && kept.startsWith("qf-run.kept."), `${kept} ${others}`);
});

test("a check whose folder cannot go when it ends does not fail for it", () => {
  const folder = left([], 0), code = 'const { scratch } = await import(process.argv[1]); (await import("node:fs")).chmodSync(scratch("held") + "/..", 0o500)';
  try {
    execFileSync(process.execPath, ["--input-type=module", "-e", code, new URL("scratch.mjs", import.meta.url).href], { env: { ...process.env, TMPDIR: folder } });
  } finally {
    for (const held of readdirSync(folder)) chmodSync(join(folder, held), 0o700); // so that this run's own end can remove it
  }
  assert.ok(readdirSync(folder).length === 1 && isRun(readdirSync(folder)[0]));
});

test("a folder under a name of before goes after three hours, and a file never", () => {
  const id = "0D1E2F3A-0000-4000-8000-00000000000A", [[, ours]] = BEFORE, isOurs = (name) => ours.test(name);
  const [old, young, file] = ["recorder-tests", "app-identity", "qf-views"].map((name) => `${name}-${id}`);
  const folder = left([old], 3.1);
  mkdirSync(join(folder, young));
  age(join(folder, young), 2.9);
  writeFileSync(join(folder, file), "a log");
  age(join(folder, file), 1000);
  assert.equal(sweep(folder, isOurs, BEFORE_HOURS), 1);
  assert.deepEqual(readdirSync(folder).sort(), [young, file].sort());
});

test("a leaving of before is known by its whole name", () => {
  const [[, ours], [, scripts]] = BEFORE, id = "0D1E2F3A-0000-4000-8000-00000000000A";
  for (const name of [`recorder-tests-${id}`, `deck-page-${id}.bundle`, `qf-views-${id}`, "qf-release-rule-aB3xY9"]) assert.match(name, ours);
  for (const name of [`hub-${id}`, `sign-in-${id}`, `reconnect-${id}`, id, `recorder-tests-${id}.txt`, "recorder-tests-notes", "qf-views", "qf-release-rule-notes-of-mine", "TemporaryDirectory.aB3xY9"]) assert.doesNotMatch(name, ours);
  for (const name of ["qf-standin-six-2.1.332-19prbw_g", "qf-start.aB3xY9"]) assert.match(name, scripts);
  for (const name of ["qf-standin-builds", "qf-standin-six", "qf-start", "qf-screens-pylib"]) assert.doesNotMatch(name, scripts);
});

test("the rule finds each way to a temporary folder, and passes a comment and a test's words", () => {
  const ways = (path, line) => found(path, `${line}\n`).length;
  for (const [path, line] of [
    ["app/a/tests/A.swift", 'let folder = FileManager.default.temporaryDirectory.appending(path: "a")'], ["app/a/tests/A.swift", 'URL(filePath: NSTemporaryDirectory())'],
    ["checks/a.test.mjs", 'mkdtempSync(join(root, "a-"))'], ["checks/a.test.mjs", 'join(tmpdir(), "a")'], ["tools/screens", 'made = mkdtemp()'],
    ["tools/tests/test-start.sh", 'scratch="$(mktemp -d)"'], ["tools/screens", 'OUT = "/tmp/qf-out"'], ["tools/standin", 'os.makedirs(f"/private/tmp/{name}")'], ["tools/tests/test-start.sh", 'cp a "$TMPDIR/a"'],
    ["tools/tests/test-start.sh", 'cd "$(getconf DARWIN_USER_TEMP_DIR)"'], ["tools/screens", 'OUT = "/var/tmp/qf-out"'], ["tools/standin", 'OUT = "/private/var/folders/ab/cd/T/out"'],
  ]) assert.equal(ways(path, line), 1, `${path}: ${line}`);
  for (const [path, line] of [
    ["app/a/tests/A.swift", '// not NSTemporaryDirectory()'], ["app/a/tests/A.swift", 'let cwd = "/tmp/hub-test"'], ["app/a/tests/A.swift", 'Scratch.place("a")'],
    ["tools/tests/test-start.sh", "# into /tmp/before"], ["tools/screens", 'open(f"{made}/tmp/a")'],
    ["tools/screens", 'LOGS = "/var/log/system.log"'],
  ]) assert.equal(ways(path, line), 0, `${path}: ${line}`);
});
