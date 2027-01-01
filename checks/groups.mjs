// What the tests that `make test` runs are to a path: which groups of Swift tests can be changed by it, and which tools and
// whether the board are started for it. tools/test runs what this names, for a session and for the landing check, and
// `node checks/proofs.mjs <path>` says it. A group is one test target of the app scheme.
//
// Nobody writes a path's groups down. They follow from three things, and each is held elsewhere:
//   - what each target compiles and which targets it is built on, from project.yml, as XcodeGen reads it. The compiler
//     refuses an import of a module that a target does not name, so a group that is built on no target of a file cannot run it
//   - what a test opens by its path while it runs, from READS below
//   - which paths no Swift stack reads, from .ci.toml
// So it errs towards more. A path that none of the three knows runs everything, and so does one that decides what runs. The
// project and .ci.toml are read as they are and as main has them, so that a file that is gone asks by where it was, a change
// of the project asks by what it changed, and no change narrows its own run.
//
// The app's framework is one module, and five groups are built on it, so a change to any file of it runs all five. Nothing
// narrower is honest today: by the names that the files use, nearly each folder of tests reaches 240 of the 337 files. A file
// of a library of its own, such as the Recorder or the Deck's page's host, asks the groups that are built on that library.
import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { before } from "./change.mjs";
import { scratch } from "./scratch.mjs";

const root = new URL("../", import.meta.url);
const text = (path) => readFileSync(new URL(path, root), "utf8");

// What a Swift file opens in the source tree while it runs, by the file whose `#filePath` leads there. Each group that is
// built on the file reads it. `*` stands for one folder. checks/groups.test.mjs refuses a `#filePath` with no row here.
export const READS = {
  "app/accounts/tests/SessionWorkTests.swift": ["recordings/room/limits/"],
  "app/deck/proof/Proof.swift": ["deck/", "recordings/room/", "app/deck/proof/questions.js"],
  "app/deck/proof/tests/FlowTests.swift": ["app/deck/proof/tests/budget.json"],
  "app/deck/tests/Page.swift": ["app/deck/tests/page/"],
  "app/deck/window/tests/Fixtures.swift": ["app/deck/window/tests/fixtures/"],
  "app/providers/tests/FixtureTests.swift": ["providers/*/fixtures/"],
  "app/stage/tests/RecordingTests.swift": ["recordings/usage/"],
  "app/stage/tests/UsageTests.swift": ["app/stage/tests/usage.txt"],
  "kit/tests/Record.swift": ["kit/tests/fixtures/"],
  "kit/tests/RecordedCardsTests.swift": ["recordings/usage/"],
  "kit/tests/RoomContractTests.swift": ["recordings/room/"],
  "kit/tests/RoomTextTests.swift": ["kit/tests/fixtures/room/"],
  "kit/tests/ScratchTests.swift": ["checks/scratch-names.json"],
};

// The paths that decide what runs or how. A change to one runs everything.
export const DECIDES = ["checks/groups.mjs", "checks/change.mjs", "tools/test", "tools/test.mjs", "tools/scratch.py"];
const SPECS = ["project.yml", "project-providers.yml", "project-version.yml"];

// What tools/tests/start.sh opens when it starts a tool, beside the tool's own sources. Its own text is of all of them, and so
// are the commands of a tool's script, which say in which configuration and scheme the tool is built, in the folder that they
// share. What a script says of itself in its comments is of that tool alone.
export const STARTS = {
  "recordings/room/cards-3/": "replay",
  "recordings/usage/empty/": "views",
};

// What tools/tests/board.sh runs or opens, beside each file that the target qota compiles itself: the board and the scripts that
// it plays, and what Kit says to the board.
export const BOARD = ["board/", "kit/engine/estimates/BoardRecord.swift", "tools/tests/board.sh", "tools/tests/hostile/"];

// A pattern's match of a path from its start: `*` is one name, `**` is all that follows.
const pattern = (glob) => glob.replace(/[.+^$()|[\]{}\\?]/g, "\\$&").replace(/\*\*/g, "\0").replace(/\*/g, "[^/]*").replace(/\0/g, ".*");
const under = (prefix, path) => new RegExp(`^${pattern(prefix)}${prefix.endsWith("/") ? "" : "(?:/|$)"}`).test(path);

// The project as XcodeGen reads it: its groups, its tools, and of each target what it compiles and which it is built on.
export function project(whole = dump(root)) {
  const { targets, schemes } = whole;
  const compiles = (target, path) =>
    (targets[target].sources ?? []).some(({ path: source, excludes = [] }) => {
      if (path !== source && !path.startsWith(`${source}/`)) return false;
      return !excludes.some((excluded) => new RegExp(`^${pattern(`${source}/${excluded}`)}(?:/|$)`).test(path));
    });
  const on = new Map();
  const builtOn = (target) => {
    if (!on.has(target)) {
      const all = new Set([target]);
      on.set(target, all);
      for (const { target: below } of targets[target].dependencies ?? []) if (below) for (const each of builtOn(below)) all.add(each);
    }
    return on.get(target);
  };
  const names = Object.keys(targets);
  return {
    whole,
    groups: schemes.QotaFolio.test.targets.map(nameOf),
    testTargets: names.filter((name) => targets[name].type === "bundle.unit-test"),
    // A program of tools/, by its target and by its script, whose name has no `-tool`.
    tools: names.filter((name) => targets[name].type === "tool" && targets[name].sources.some(({ path }) => path.startsWith("tools/")))
      .map((target) => ({ target, name: target.replace(/-tool$/, "") })),
    compiling: (path) => names.filter((target) => compiles(target, path)),
    builtOn,
  };
}

// XcodeGen writes a group with no setting of its own in the scheme as its name alone.
const nameOf = (target) => target.name ?? target;
const dump = (folder) => JSON.parse(execFileSync("xcodegen", ["dump", "--no-env", "--spec", "project.yml", "--project-root", ".", "--type", "parsed-json"], { cwd: folder, maxBuffer: 1 << 28 }));

// The project and .ci.toml at the last commit that this branch shares with main, or nothing where git or XcodeGen cannot say.
export function onMain() {
  try {
    const folder = scratch("project");
    for (const spec of SPECS) {
      let held;
      try {
        held = before(spec);
      } catch {
        continue; // main has no such file, and then its project.yml does not include it
      }
      writeFileSync(join(folder, spec), held);
    }
    return { spec: project(dump(folder)), table: before(".ci.toml"), text: before };
  } catch {
    return undefined;
  }
}

// The targets whose lists of files changed between two readings of the project, and the groups that are new or changed in any
// way. Undefined when anything else changed, such as a setting, a package or what a target is built on, which can be felt
// everywhere. The order of the keys says nothing, and the two numbers of the version are no part of it.
export function moved(was, is) {
  const isTest = ({ type }) => type === "bundle.unit-test";
  const sorted = (_, value) => value && typeof value === "object" && !Array.isArray(value) ? Object.fromEntries(Object.entries(value).sort(([a], [b]) => (a < b ? -1 : 1))) : value;
  const same = (a, b) => JSON.stringify(a, sorted) === JSON.stringify(b, sorted);
  const rest = ({ targets, schemes, settings, include, ...others }) => ({
    ...others,
    settings: JSON.parse(JSON.stringify(settings).replace(/"(MARKETING_VERSION|CURRENT_PROJECT_VERSION)":"[^"]*",?/g, "").replace(/,}/g, "}")),
    targets: Object.fromEntries(Object.entries(targets).filter(([, target]) => !isTest(target)).map(([name, { sources, ...target }]) => [name, target])),
    schemes: { ...schemes, QotaFolio: { ...schemes.QotaFolio, test: { ...schemes.QotaFolio.test, targets: [] } } },
  });
  if (!same(rest(was), rest(is))) return undefined;
  const run = ({ schemes }, name) => schemes.QotaFolio.test.targets.find((target) => nameOf(target) === name);
  return Object.keys(is.targets).filter((name) => {
    const [old, now] = [was.targets[name], is.targets[name]];
    return isTest(now) ? !same(old, now) || !same(run(was, name), run(is, name)) : !same(old.sources, now.sources);
  });
}

// Whether a script of the shell says another thing than on main, its whole lines of comment left out.
function saysAnother(path, was) {
  const commands = (script) => script.split("\n").filter((line) => !/^\s*#/.test(line)).join("\n");
  try {
    return commands(was.text(path)) !== commands(text(path));
  } catch {
    return true; // there is no main to ask, or the script is new, or it is gone
  }
}

// The stacks that .ci.toml gives a path, by the sections the landing check reads, or undefined where no line knows it.
export function stacks(path, table = text(".ci.toml")) {
  const rows = { paths: [], only: [] };
  let section;
  for (const line of table.split("\n")) {
    section = /^\[(\w+)\]/.exec(line)?.[1] ?? section;
    const row = /^"([^"]*)"\s*=\s*\[([^\]]*)\]/.exec(line);
    if (row && rows[section] && path.startsWith(row[1])) rows[section].push({ prefix: row[1], named: row[2].match(/\w+/g) ?? [] });
  }
  const alone = rows.only.sort((a, b) => b.prefix.length - a.prefix.length)[0];
  if (alone) return alone.named;
  return rows.paths.length > 0 ? rows.paths.flatMap(({ named }) => named) : /\.(md|mdx|markdown)$/i.test(path) ? [] : undefined;
}

// What these paths ask: the groups, the tools to start, `all` for all of them again after a build of one, the board, and
// whether anything of the app is built of them. With no paths, as where git cannot say what changed, it is everything.
// `was` is what onMain() gives, and without it a change of the project asks everything.
export function asked(paths, { spec = project(), was, table = text(".ci.toml") } = {}) {
  const everything = (because) => ({
    groups: spec.groups, tools: spec.tools.map(({ name }) => name), all: true, board: true, builds: true, everything: because,
  });
  if (!paths) return everything("git finds no commit that this branch shares with main");
  const reached = new Set(), started = new Set();
  let all = false, board = false, builds = false;
  for (const path of paths) {
    if (DECIDES.includes(path)) return everything(`${path} decides what runs`);
    const read = (was && stacks(path, was.table)) ?? stacks(path, table);
    if (read && !read.includes("swift") && !stacks(path, table)?.includes("swift")) continue;
    let compiling;
    if (SPECS.includes(path)) {
      compiling = was && moved(was.spec.whole, spec.whole);
      if (!compiling) return everything(`${path} changes more than which files a target compiles`);
      builds = true;
    } else compiling = [...new Set([...spec.compiling(path), ...(was?.spec.compiling(path) ?? [])])];
    const readers = Object.keys(READS).filter((file) => READS[file].some((opened) => under(opened, path)));
    const starts = [
      ...spec.tools.filter(({ target }) => compiling.includes(target)).map(({ name }) => name),
      ...Object.keys(STARTS).filter((opened) => path.startsWith(opened)).map((opened) => STARTS[opened]),
    ];
    const script = spec.tools.find(({ name }) => path === `tools/${name}`);
    if (script) starts.push(script.name);
    const isOfAll = path === "tools/tests/start.sh" || (script && saysAnother(path, was));
    const runsBoard = compiling.includes("qota") || BOARD.some((prefix) => path.startsWith(prefix));
    if (!SPECS.includes(path) && !isOfAll && !runsBoard && compiling.length + readers.length + starts.length === 0) return everything(`nobody is known to read ${path}`);
    for (const target of [...compiling, ...readers.flatMap(spec.compiling)]) reached.add(target);
    for (const name of starts) started.add(name);
    all ||= Boolean(isOfAll);
    board ||= runsBoard;
    builds ||= compiling.length > 0;
  }
  return {
    groups: spec.groups.filter((group) => [...spec.builtOn(group)].some((target) => reached.has(target))),
    tools: spec.tools.map(({ name }) => name).filter((name) => all || started.has(name)),
    all, board, builds,
  };
}

// The groups that compile the tests nearest to a path, such as app/vault/tests/ for a file of app/vault/: what a person runs
// while he works on it.
export function nearest(path, files, spec = project()) {
  if (spec.groups.includes(path)) return [path];
  for (let folder = path.replace(/\/?$/, "/"); folder !== "/" && folder !== ""; folder = folder.replace(/[^/]*\/$/, "")) {
    const tests = files.filter((file) => file.endsWith(".swift") && (file.startsWith(`${folder}tests/`) || (folder.endsWith("/tests/") && file.startsWith(folder))) && /@Test\b/.test(text(file)));
    const own = spec.groups.filter((group) => tests.some((file) => spec.compiling(file).includes(group)));
    if (own.length > 0) return own;
  }
  return [];
}

// What a choice says of itself, in a few words.
export function said({ groups, tools, all, board, builds, everything }, spec = project()) {
  if (everything) return `everything, because ${everything}`;
  const parts = [groups.length > 0 ? `${groups.length} of the ${spec.groups.length} groups of Swift tests, ${groups.join(", ")}` : "no Swift test"];
  if (tools.length > 0) parts.push(`the start of ${all ? "each tool, twice" : tools.join(", ")}`);
  if (board) parts.push("the board in a built qota");
  if (groups.length === 0 && builds) parts.push("the build, which compiles or copies it");
  return parts.join(", and ");
}
