// A tool of this repository shows nothing on the owner's screen and asks him nothing, unless he gave his word. On
// 31 December 2026 a session looked something up in AppKit by starting the built views-tool in a debugger. A debugger
// starts its program as a process that answers for itself, and not for the terminal that ran it. The worktree lay under
// his Desktop, so macOS put a question on his screen, "views-tool would like to access files in your Desktop folder". It
// stood there for more than an hour, and every test run behind it hung.
//
// So this rule reads each script and source file of tools/, the Makefile and the scripts of the verify skill, and refuses
// what starts a program that way, brings up a question or changes his answer to one: a debugger, `open`, launchd,
// AppleScript, a profiler, a spawn that disclaims, a call that asks for Accessibility, the screen or Automation, and tccutil. A tool is started by its own script
// or by make, and answers for the terminal.
//
// What it cannot do: it holds what is committed. It cannot hold what an agent types, and that was the cause on
// 31 December. The hard line in every brief, and in the page briefs/workspace.md, holds that. Nor does it see a command
// whose name is put together while a script runs, or one inside a program that a script starts.
//
// A command is refused where a comment is not. A question that macOS answers without showing it, such as
// AXIsProcessTrusted() or CGPreflightScreenCaptureAccess(), is not refused.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { test } from "node:test";
import { appFiles, lineAt, read, report } from "./tree.mjs";

const SKILL = ".claude/skills/verify-qotafolio/bin/";

// The lines of the repository that hold one of these on purpose, whole. Each row says which verb of qfv reaches its lines,
// and each such verb is one that the verify skill's SKILL.md marks as needing the owner's word. No verb that runs with
// nobody's word reaches one: build, list, doctor, help, log, room, health, uninstall and `update --dry` pass none of them,
// and `qfv-deck --selftest` leaves at the top of its script. `qfv launch` puts the app on his screen by starting it by its
// path, and needs no line here. A line that is not in its file any more is a breach too, and so is a new one beside these.
const AT_HIS_WORD = [
  {
    path: `${SKILL}qfv`,
    why: "`qfv shot` alone reaches them: it takes a picture of the lane's app and stops when none runs, and only `qfv launch` starts one, at his word",
    lines: [
      'screencapture -x -R"$x,$y,$w,$h" "$file"',
      'screencapture -x -o -l"$(echo "$found" | field window.number)" "$file"',
    ],
  },
  {
    path: `${SKILL}qfv-deck`,
    why: "`qfv deck` alone reaches them, at his word: it opens, moves and closes an iTerm2 window of its own under the Deck, puts the app that was in front back, and samples the lane's app while it does",
    lines: [
      'p = subprocess.run(["/usr/bin/osascript", "-e", script], capture_output=True, text=True, timeout=timeout)',
      'sampler = subprocess.Popen(["/usr/bin/sample", str(proc.pid), str(SAMPLE), "-mayDie", "-file", f"{evidence}/sample.txt"],',
      String.raw`subprocess.run(["/usr/bin/osascript", "-e", f'tell application id "{J.ITERM}"\n  try\n    tell (window id {window})\n      repeat with t in tabs\n        repeat with s in sessions of t\n'`,
      String.raw`subprocess.run(["/usr/bin/osascript", "-e", f'tell application id "{J.ITERM}"\n  try\n    close (window id {window})\n  end try\nend tell'],`,
      `subprocess.run(["/usr/bin/osascript", "-e", f'tell application id {as_string(started["front"])} to activate'],`,
    ],
  },
  {
    path: `${SKILL}qfv-update`,
    why: "`qfv update` without --dry alone reaches them, at his word each time: it starts its scratch copy of the app as Finder does, because Sparkle starts the new one so, and at its end takes the lane's jobs out of launchd and resets what macOS recorded for the lane's own identifier. With --dry it returns before either `open`, and its cleanup skips launchd and tccutil",
    lines: [
      'run("/usr/bin/open", "-g", "--stdout", STDOUT, "--stderr", STDOUT, INSTALLED)',
      'run("/usr/bin/open", "-g", INSTALLED)',
      'jobs = [l.split()[-1] for l in run("/bin/launchctl", "list").stdout.splitlines() if BUNDLE_ID in l]',
      'run("/bin/launchctl", "remove", job)',
      'run("/usr/bin/tccutil", "reset", service, BUNDLE_ID)',
    ],
  },
];

// A command whose name is a word of plain English: by its path, as the first word that a program is started with, or, in a
// script of the shell, where a command stands.
const quoted = (name) =>
  String.raw`\/bin\/${name}\b|(?:(?<![\w)\]])\[|\b(?:run|call|check_call|check_output|system|popen|Popen|spawn\w*|exec\w*)\()\s*f?["'\x60]${name}(?=["'\x60 ])|["'\x60]${name} +(?=[-\/~$.{])`;
const command = (name) => ({
  anywhere: new RegExp(quoted(name), "g"),
  shell: new RegExp(String.raw`${quoted(name)}|(?:^|[;&|({!\x60]|\b(?:then|do|else|if|while|exec|env|nohup|command|time|sudo|xargs)\b)[ \t@-]*${name}(?=[ \t]+[^\s=)])`, "gm"),
});
const word = (pattern) => ({ anywhere: pattern, shell: pattern });

const BY_ITS_SCRIPT = "Start the tool by its script in tools/ or by make, and have it print what you want to know.";
const REFUSED = [
  { is: "a debugger, which starts a program as one that answers for itself, so that macOS asks him about it", finds: [word(/\b(?:lldb|debugserver|gdb)\b/g)], fix: BY_ITS_SCRIPT },
  {
    is: "a way to open an app, a page or a folder on his screen",
    finds: [command("open"), word(/\bNSWorkspace\s*\.\s*shared\s*\.\s*(?:open|launch)\w*|\b(?:openApplication|launchApplication|LSOpen\w+)\b/g)],
    fix: `${BY_ITS_SCRIPT} The app on his screen is the verify skill's, by qfv launch, at his word.`,
  },
  { is: "launchd, which starts a program that answers for itself", finds: [word(/\blaunchctl\b/g)], fix: BY_ITS_SCRIPT },
  {
    is: "AppleScript or an Apple event, which acts on another app and has macOS ask him for Automation",
    finds: [word(/\bosascript\b(?!\.log)|\b(?:NSAppleScript|OSAScript|ScriptingBridge|SBApplication|AEDeterminePermissionToAutomateTarget)\b/g)],
    fix: "Read or press the app's own views in the tool's process, as tools/signin-places does.",
  },
  {
    is: "a profiler, which reaches into a program that runs or starts one itself",
    finds: [word(/\b(?:[Ii]nstruments|xctrace|xcprof|spindump|dtrace)\b/g), command("sample")],
    fix: "Time the work in the tool itself, as tools/replay --perf does.",
  },
  { is: "tccutil, which changes what he has allowed in his privacy settings", finds: [word(/\btccutil\b/g)], fix: "A tool changes no setting of his Mac. Leave what macOS recorded as it is." },
  { is: "a spawn that disclaims the program, so that macOS asks him about it", finds: [word(/\b\w+_\w*disclaim\w*/g)], fix: "Start the program as a child that the terminal answers for." },
  {
    is: "a question of macOS's for Accessibility, the screen or the keyboard",
    finds: [word(/\b(?:AXIsProcessTrustedWithOptions|kAXTrustedCheckOptionPrompt|AXTrustedCheckOptionPrompt|PaneAccess\s*\.\s*ask|CGRequest\w+Access|IOHIDRequestAccess|ScreenCaptureKit|SCStream\w*|SCShareableContent|SCScreenshotManager|CGWindowListCreateImage\w*|CGDisplayCreateImage\w*|CGDisplayStream\w*|screencapture)\b/g)],
    fix: "Draw the view in the tool's process, as tools/views does, and ask only what macOS answers without showing it, such as AXIsProcessTrusted().",
  },
];

// The language of a file, by its name or its first line: what begins a comment in it, what begins a string, and which
// strings hold more than one line.
function language(path, text) {
  const first = text.slice(0, text.indexOf("\n"));
  if (/\.py$/.test(path) || /^#!.*python/.test(first)) return { comment: "#", strings: ['"""', "'''", '"', "'"], prose: true };
  if (/\.swift$/.test(path) || /^#!.*swift/.test(first)) return { comment: "//", strings: ['"""', '"'] };
  if (/\.(?:[cm]?js|ts|[chm])$/.test(path)) return { comment: "//", strings: ["`", '"', "'"] };
  return { comment: "#", strings: ['"', "'"], shell: true };
}

// The text with its comments turned to spaces, and a long string of Python's that stands as a statement too, which is prose.
// The other strings stay, because the name of a command is one. A short string ends with its line at the latest.
function uncommented(path, text) {
  const { comment, strings, prose } = language(path, text);
  let out = "", i = 0;
  const past = (mark, from) => (text.indexOf(mark, from) < 0 ? text.length : text.indexOf(mark, from) + mark.length);
  const take = (end, blank) => {
    out += blank ? text.slice(i, end).replace(/[^\n]/g, " ") : text.slice(i, end);
    i = end;
  };
  while (i < text.length) {
    const mark = strings.find((mark) => text.startsWith(mark, i));
    if (text.startsWith(comment, i) && (comment === "//" || i === 0 || /[\s;]/.test(text[i - 1]))) take(past("\n", i), true);
    else if (comment === "//" && text.startsWith("/*", i)) take(past("*/", i + 2), true);
    else if (mark) {
      const isLong = mark.length === 3 || mark === "`", stands = prose && isLong && /(?:^|\n)[ \t]*[rRbBuU]?$/.test(text.slice(Math.max(0, i - 200), i));
      let end = i + mark.length;
      while (end < text.length && !text.startsWith(mark, end) && (isLong || text[end] !== "\n")) end += text[end] === "\\" ? 2 : 1;
      take(text.startsWith(mark, end) ? end + mark.length : end, stands);
    } else take(i + 1, false);
  }
  return out;
}

// What the rule finds in a file: the index of each, and the word itself.
function found(path, text) {
  const code = uncommented(path, text), kind = language(path, text).shell ? "shell" : "anywhere";
  return REFUSED.flatMap(({ is, finds, fix }) =>
    finds.flatMap((find) => [...code.matchAll(find[kind])].map((m) => {
      const index = m.index + m[0].search(/[\w/]/);
      return { index, says: `${m[0].trim().replace(/\s+/g, " ")}: ${is}. ${fix}` };
    })),
  );
}

const skill = execFileSync("git", ["ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", SKILL], { cwd: new URL("../", import.meta.url) })
  .toString().split("\0").filter(Boolean);
const sources = [...appFiles.filter((p) => p === "Makefile" || (p.startsWith("tools/") && !p.endsWith(".md"))), ...skill];
const lineOf = (text, index) => text.split("\n")[lineAt(text, index) - 1].trim();
report(
  "tools that show him nothing and ask him nothing",
  sources.length,
  sources.flatMap((path) => {
    const text = read(path), excused = AT_HIS_WORD.filter((row) => row.path === path).flatMap((row) => row.lines);
    return found(path, text)
      .filter(({ index }) => !excused.includes(lineOf(text, index)))
      .map(({ index, says }) => `${path}:${lineAt(text, index)} holds ${says}`);
  }).concat(AT_HIS_WORD.flatMap(({ path, why, lines }) => {
    const held = sources.includes(path) ? found(path, read(path)).map(({ index }) => lineOf(read(path), index)) : [];
    return lines.filter((line) => !held.includes(line))
      .map((line) => `checks/quiet-tools.test.mjs:1 excuses a line that ${path} does not hold any more: ${line.slice(0, 80)}. It was there because ${why}. Take it out of AT_HIS_WORD, or write it as it is now.`);
  })),
);

test("the rule tells a command from a word, a comment and a function of the same name", () => {
  const refuses = (path, text) => found(path, text).length;
  for (const [path, line] of [
    ["a.sh", 'lldb -b "$tool"'], ["a.sh", '"$tool" && open "$folder"'], ["Makefile", "\t@open .build/picture.png"], ["a.sh", "if open -a QotaFolio; then"],
    ["a.sh", "sample $pid 5"], ["a.sh", "xcrun xctrace record --launch -- $tool"], ["a.py", 'subprocess.run(["open", "-a", app])'], ["a.py", 'os.system(f"open {path}")'],
    ["a.mjs", 'spawnSync("open", [page])'], ["a.swift", 'process.executableURL = URL(filePath: "/usr/bin/open")'], ["a.swift", "NSWorkspace.shared\n  .openApplication(at: app, configuration: .init())"],
    ["a.sh", "tccutil reset SystemPolicyDesktopFolder views-tool"], ["a.swift", 'dlsym(all, "responsibility_spawnattrs_setdisclaim")'], ["a.swift", "PaneAccess.ask()"], ["a.swift", "import ScreenCaptureKit"],
  ]) assert.equal(refuses(path, `${line}\n`), 1, `${path}: ${line}`);
  for (const [path, line] of [
    ["a.sh", "# open it in lldb"], ["a.sh", "ls  # then open the folder"], ["a.sh", 'echo "He has the panel open now"'], ["a.py", 'with open(path) as f:'], ["a.py", '"""Run\nosascript by hand.\n"""'],
    ["a.py", 'subprocess.run([window_tool, "sample", "20"])'], ["a.py", 'state in ("open", "connected")'], ["a.swift", "/// lldb /* */ says it"], ["a.swift", "open class Card {}"],
    ["a.swift", "func open(_ url: URL) async -> Bool {"], ["a.swift", "guard AXIsProcessTrusted() else { return }"], ["a.swift", 'say("open-panel-with-no-account")'],
  ]) assert.equal(refuses(path, `${line}\n`), 0, `${path}: ${line}`);
});
