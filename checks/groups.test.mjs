// tools/test runs what checks/groups.mjs says that a change reads, for a session and for the landing check. What it leaves out
// does not run, and nothing says so. So four things are held here: that every test is in one group and every group in the
// scheme, that a test which opens a file by its own path or through its bundle says which, that .ci.toml gives the Swift stack
// every path that the build or a test reads and every path that runs everything, and what some paths ask, each worked out by
// hand from project.yml.
import assert from "node:assert/strict";
import { test } from "node:test";
import { BOARD, DECIDES, READS, STARTS, VERSION, asked, nearest, project, stacks } from "./groups.mjs";
import { appFiles, lineAt, read, report } from "./tree.mjs";
import { swiftCode } from "./swift.mjs";

const spec = project();
const swift = appFiles.filter((path) => path.endsWith(".swift"));
const groupsOf = (path) => spec.compiling(path).filter((target) => spec.testTargets.includes(target));

report("every group is in the app scheme's test action, which", spec.testTargets.length, spec.testTargets
  .filter((target) => !spec.groups.includes(target))
  .map((target) => `project.yml:${lineAt(read("project.yml"), read("project.yml").indexOf(`  ${target}:`))} makes the group ${target}, and no run has it. Add it to the targets of the scheme QotaFolio's test.`));

const tests = swift.filter((path) => /@Test\b/.test(swiftCode(read(path))));
report("every file of tests is in one group, which", tests.length, tests.flatMap((path) => {
  const groups = groupsOf(path);
  if (groups.length === 1) return [];
  return [groups.length === 0
    ? `${path}:1 holds tests that no group compiles, so they never run. Add its folder to the sources of a group in project.yml.`
    : `${path}:1 holds tests that ${groups.join(" and ")} both run. Move what the two share into a file with no test in it, as app/collector/tests/Polls.swift is.`];
}));

// What a program reads of the source tree begins at a #filePath, and what it reads of the app beside it at a Bundle(for:).
// A tool is no test: its start has rows of its own.
const FINDS = /#file(Path|ID)?\b|\bBundle\(for:/;
const opening = swift.filter((path) => FINDS.test(swiftCode(read(path))) && spec.groups.some((group) => spec.compiling(path).some((target) => spec.builtOn(group).has(target))));
const ROWS = "checks/groups.mjs";
const row = (path) => `${ROWS}:${lineAt(read(ROWS), Math.max(0, read(ROWS).indexOf(`"${path}"`)))}`;
report("every file that a test opens by its path has a row in READS, which", opening.length, [
  ...opening.filter((path) => !READS[path]).map((path) => `${path}:${lineAt(read(path), read(path).search(FINDS))} finds a file by #filePath or through its bundle, and READS of ${ROWS} does not say which, so a change to that file runs no test. Add the row.`),
  ...Object.keys(READS).filter((path) => !opening.includes(path)).map((path) => `${row(path)} says what ${path} opens, and it has no #filePath and no Bundle(for:), or no group compiles it. Take the row out, or name the file as it is now.`),
  ...Object.entries(READS).flatMap(([path, opened]) => opened.filter((prefix) => !appFiles.some((file) => new RegExp(`^${prefix.replaceAll("*", "[^/]+")}`).test(file)))
    .map((prefix) => `${row(path)} says that ${path} opens ${prefix}, and no file is there. Name what it opens as it is now.`)),
]);

const named = [...DECIDES, ...Object.keys(STARTS), ...BOARD];
report("every path that the map names holds a file, which", named.length, named.filter((path) => !appFiles.some((file) => file.startsWith(path)))
  .map((path) => `${row(path)} names ${path}, and no file is there, so a change to what it was asks less than it should. Name it as it is now.`));

// The landing check calls tools/test only where .ci.toml gives a changed path the Swift stack.
const runsAll = [...DECIDES, VERSION];
const unread = appFiles.filter((path) => !stacks(path)?.includes("swift") && (runsAll.includes(path) || spec.compiling(path).length > 0 || Object.values(READS).flat().some((prefix) => path.startsWith(prefix))));
report("every path that the Swift stack reads lists swift in .ci.toml, which", appFiles.length, unread
  .map((path) => `.ci.toml:1 gives ${path} no swift, and ${runsAll.includes(path) ? "a change to it runs everything" : "the build compiles it or a test opens it"}, so a landing that changes it alone runs no Swift test. Add swift to its line.`));

const FRAMEWORK = ["AppTests", "AccountsTests", "ViewsTests", "HubTests", "DeckHolderTests"];
test("a path asks each group that is built on what compiles it or that opens it, and no other", () => {
  const groups = (...paths) => asked(paths, { spec }).groups.toSorted();
  const are = (paths, wanted) => assert.deepEqual(groups(...[paths].flat()), wanted.toSorted(), String(paths));
  // A file of the app's framework, which five groups are built on, and one of the old tree in the same framework.
  are("app/views/panel/content/PanelContent.swift", FRAMEWORK);
  are("Sources/QotaFolioKit/Settings/SettingsView.swift", FRAMEWORK);
  // The Recorder is a library that the framework carries.
  are("app/recorder/Recorder.swift", [...FRAMEWORK, "StoreTests"]);
  are("app/outside/iterm2/WindowList.swift", [...FRAMEWORK, "ITerm2Tests", "PanesTests", "DeckWindowTests", "DeckPanelTests"]);
  // Everything but the three that know nothing of Kit: the Deck's host, iTerm2's windows and its panes.
  are("kit/model/Account.swift", spec.groups.filter((group) => !["DeckHostTests", "ITerm2Tests", "PanesTests"].includes(group)));
  // A test asks its own group, and a stand-in the groups that compile it.
  are("app/views/panel/tests/VisitTests.swift", ["ViewsTests"]);
  are("app/collector/tests/Polls.swift", ["AppTests", "AccountsTests"]);
  // What is opened while a test runs: the page, a recording, a fixture.
  are("deck/deck.js", ["DeckProofTests", "DeckPanelTests"]);
  are("recordings/room/limits/posts.jsonl", ["AccountsTests", "KitTests", "DeckProofTests", "DeckPanelTests"]);
  are("providers/claude/fixtures/new.json", ["AppTests"]);
  // An image, which the views' tests take from the app that the build put beside the framework.
  are("Assets/Assets.xcassets/QotaFolioGlyph.imageset/Contents.json", FRAMEWORK);
  are("providers/claude/mark.xcassets/Contents.json", FRAMEWORK);
  // A file that is gone still asks by where it was, and two paths ask what each asks.
  are(["app/deck/tests/Gone.swift", "app/health/tests/Gone.swift"], ["DeckHostTests", "HealthTests"]);
  // The app alone is built of these, and no rule's path asks a Swift test.
  are("Sources/App/AppDelegate.swift", []);
  are(["docs/release/README.md", "checks/walls.mjs", "plugin/mod/register.ts", "tools/release/ship.sh"], []);
});

test("a path that nobody is known to read runs everything, and so do one that decides what runs and the version", () => {
  for (const path of ["new/folder/a.swift", "app/main/QotaFolio.entitlements", "providers/claude/provider.json", "project.yml", "tools/test", "checks/groups.mjs", "tools/new.py", "project-version.yml"]) {
    const { groups, tools, all, board } = asked(["docs/a.md", path], { spec });
    assert.deepEqual([groups, tools.length, all, board], [spec.groups, spec.tools.length, true, true], path);
  }
  assert.deepEqual(asked(undefined, { spec }).groups, spec.groups);
});

// The project as it is, and as main would have it if `edit` had not been made yet.
const onMain = (edit, table = read(".ci.toml")) => {
  const whole = structuredClone(spec.whole);
  edit(whole);
  return { spec: project(whole), table };
};
test("a change of the project asks by the files that it gives or takes from a target, and everything when it changes more", () => {
  const groups = (edit) => asked(["project.yml"], { spec, was: onMain(edit) });
  const sources = (target, path) => (whole) => whole.targets[target].sources.push({ path, excludes: [] });
  assert.deepEqual(groups(() => {}).groups, []); // a comment alone
  assert.deepEqual(groups(sources("QotaFolioKit", "app/gone")).groups.toSorted(), FRAMEWORK.toSorted());
  assert.deepEqual(groups(sources("ViewsTests", "app/gone/tests")).groups, ["ViewsTests"]);
  assert.deepEqual(groups((whole) => { delete whole.targets.ViewsTests; whole.schemes.QotaFolio.test.targets = whole.schemes.QotaFolio.test.targets.filter(({ name }) => name !== "ViewsTests"); }).groups, ["ViewsTests"]);
  assert.deepEqual(groups(sources("replay", "tools/gone.swift")).tools, ["replay"]);
  for (const edit of [
    (whole) => { whole.targets.Kit.settings.SKIP_INSTALL = "NO"; },
    (whole) => { whole.targets.replay.dependencies.pop(); },
    (whole) => { whole.packages.GRDB.exactVersion = "7.0.0"; },
    (whole) => { delete whole.targets.Panes; for (const target of Object.values(whole.targets)) target.dependencies = target.dependencies.filter(({ target: below }) => below !== "Panes"); },
  ]) assert.match(groups(edit).everything ?? "", /changes more than/);
});

test("no change narrows its own run: a file that is gone asks by where it was, and .ci.toml on main still speaks", () => {
  const was = onMain((whole) => whole.targets.DeckHost.sources.push({ path: "app/gone", excludes: [] }));
  assert.deepEqual(asked(["app/gone/A.swift"], { spec, was }).groups, asked(["app/deck/DeckHost.swift"], { spec }).groups);
  const quieter = read(".ci.toml").replace('"kit/" = ["swift", "node"]', '"kit/" = ["node"]');
  assert.deepEqual(asked(["kit/model/Account.swift"], { spec, was: onMain(() => {}), table: quieter }).groups, asked(["kit/model/Account.swift"], { spec }).groups);
  assert.deepEqual(asked(["kit/model/Account.swift"], { spec, was: onMain(() => {}, quieter) }).groups, asked(["kit/model/Account.swift"], { spec }).groups);
});

test("a tool is started for its own Swift and for a recording that its start reads, and all are for a script or for the starter", () => {
  const starts = (path) => (({ tools, all, board }) => [tools.toSorted().join(), all, board])(asked([path], { spec }));
  assert.deepEqual(starts("tools/hub.swift"), ["hub", false, false]);
  assert.deepEqual(starts("tools/signin-places-world.swift"), ["signin-places", false, false]);
  assert.deepEqual(starts("recordings/room/cards-3/posts.jsonl"), ["replay", false, false]);
  assert.deepEqual(starts("kit/tests/fixtures/moments.json"), ["forecast", false, false]);
  assert.deepEqual(starts("Assets/Assets.xcassets/QotaFolioGlyph.imageset/Contents.json"), ["views", false, false]);
  assert.deepEqual(starts("app/views/panel/content/PanelContent.swift"), ["", false, false]);
  for (const path of ["tools/hub", "tools/tests/start.sh"]) assert.deepEqual(starts(path), [spec.tools.map(({ name }) => name).toSorted().join(), true, false]);
  for (const path of ["board/board.js", "app/board/BoardHost.swift", "Sources/Qota/main.swift", "tools/tests/board.sh", "tools/tests/hostile/cpu.js"]) assert.deepEqual(starts(path), ["", false, true], path);
});

test("the group to run while working on a path is the one of the nearest tests", () => {
  const near = (path) => nearest(path, appFiles, spec);
  assert.deepEqual(near("app/views/panel/content/PanelContent.swift"), ["ViewsTests"]);
  assert.deepEqual(near("app/views/panel/graph/Ceiling.swift"), ["GraphTests"]);
  assert.deepEqual(near("app/recorder/"), ["StoreTests"]);
  assert.deepEqual(near("kit/room/Room.swift"), ["KitTests"]);
  assert.deepEqual(near("docs/release/README.md"), []);
});
