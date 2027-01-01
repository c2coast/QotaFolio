// The program of tools/test, whose head says how it is called.
//
// The build goes unsigned into .build/DerivedData, which git ignores. On a landing it is the check's own build instead: the
// check has just made it and says where by CI_OUT, and .build/DerivedData becomes a link to it, so that no script of tools/
// builds again what is there. Another build that stands there already is refused, so that no landing passes on a build of
// other code. The Swift tests come first, because a tool's own build can take a framework away from them.
//
// The verdict is read from Xcode's result bundle, .build/test.xcresult, and not from its exit alone. A group that ran no test
// is a failure: so ends a bundle that could not be loaded. So is a test that was skipped, as it is at a landing. The whole log of
// Xcode is .build/test.log.
import { execFileSync, spawnSync } from "node:child_process";
import { closeSync, existsSync, lstatSync, mkdirSync, openSync, readFileSync, realpathSync, rmSync, symlinkSync } from "node:fs";
import { arch } from "node:process";
import { fileURLToPath } from "node:url";
import { asked, onMain, project, said } from "../checks/groups.mjs";
import { changed } from "../checks/change.mjs";
import { fromRoot } from "../checks/proofs.mjs";

process.chdir(fileURLToPath(new URL("../", import.meta.url)));
const LOG = ".build/test.log", RESULT = ".build/test.xcresult", DERIVED = ".build/DerivedData";
const words = process.argv.slice(2);
const isLanding = words[0] === "--landing", isWhole = words[0] === "--all";
if (words.find((word) => word.startsWith("-")) && !((isLanding || isWhole) && words.length === 1)) {
  console.error(`usage: tools/test [<path or group> ... | --all | --landing]`);
  process.exit(64);
}

const spec = project(), was = onMain();
const choice = isWhole ? { ...asked(undefined, { spec }), everything: undefined } : chosen();
function chosen() {
  const groups = words.filter((word) => spec.groups.includes(word));
  const paths = words.filter((word) => !groups.includes(word));
  if (words.length > 0 && paths.length === 0) return { groups, tools: [] };
  // A word that is nothing would ask everything, as a path that nobody knows does, and is most often a name misspelt.
  const nothing = paths.filter((path) => !isLanding && !existsSync(path) && ![spec, was?.spec].some((each) => each?.compiling(fromRoot(path)).length > 0));
  if (nothing.length > 0) {
    console.error(`${nothing.join(", ")}: no file, no folder and no group of tests. The groups are ${spec.groups.join(", ")}.`);
    process.exit(64);
  }
  const read = asked(isLanding || words.length === 0 ? changed() : tracked(paths.map(fromRoot)), { spec, was });
  return { ...read, groups: spec.groups.filter((group) => groups.includes(group) || read.groups.includes(group)) };
}
// A folder is asked by each of its files, those that git would commit.
function tracked(paths) {
  return paths.flatMap((path) => {
    if (!path.endsWith("/")) return [path];
    const files = execFileSync("git", ["ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", path]).toString().split("\0").filter(Boolean);
    return files.length > 0 ? files : [path];
  });
}

const red = [];
const fail = (line) => {
  red.push(line.split("\n")[0]);
  console.log(`✘ ${line}`);
};
function end() {
  // What failed once more, in the last lines, because the landing's account keeps those alone.
  if (red.length > 0) for (const line of red.slice(0, 8)) console.log(`  ✘ ${line.slice(0, 300)}`);
  console.log(red.length > 0 ? `test: fail. Xcode's log is ${LOG}.` : "test: pass");
  process.exit(red.length > 0 ? 1 : 0);
}

console.log(`test: ${said(choice, spec)}`);
mkdirSync(".build", { recursive: true });
if (isLanding) {
  const built = `${process.env.CI_OUT}/DerivedData`;
  if (!existsSync(built)) {
    fail(`--landing runs on the landing check's build, and there is none at ${built}. Run tools/test.`);
    end();
  }
  if (!lstatSync(DERIVED, { throwIfNoEntry: false })) symlinkSync(built, DERIVED);
  else if (!existsSync(DERIVED) || realpathSync(DERIVED) !== realpathSync(built)) {
    fail(`--landing runs on the landing check's build at ${built}, and ${DERIVED} is another build. Run the check on a fresh clone.`);
    end();
  }
}

if (!isLanding && (choice.groups.length > 0 || choice.builds)) {
  execFileSync("xcodegen", ["generate", "--no-env", "--quiet", "--spec", "project.yml", "--project", ".", "--project-root", "."], { stdio: "inherit" });
}
if (choice.groups.length > 0 || (choice.builds && !isLanding)) swiftTests();
if (red.length > 0) end();
if (choice.tools.length > 0) script("tools/tests/start.sh", choice.all ? [] : choice.tools);
if (choice.board) script("tools/tests/board.sh");
end();

function swiftTests() {
  rmSync(RESULT, { recursive: true, force: true });
  const action = choice.groups.length === 0 ? "build-for-testing" : isLanding ? "test-without-building" : "test";
  const log = openSync(LOG, "w");
  const { status } = spawnSync("xcodebuild", [
    action, "-project", "QotaFolio.xcodeproj", "-scheme", "QotaFolio", "-destination", `platform=macOS,arch=${arch === "x64" ? "x86_64" : arch}`,
    "-derivedDataPath", DERIVED, ...(action === "build-for-testing" ? [] : ["-resultBundlePath", RESULT]),
    ...choice.groups.map((group) => `-only-testing:${group}`), "CODE_SIGNING_ALLOWED=NO",
  ], { stdio: ["ignore", log, log] });
  closeSync(log);
  const groups = choice.groups.length > 0 && existsSync(RESULT) ? results() : [];
  for (const group of choice.groups) {
    const { tests, seconds } = groups.find(({ name }) => name === group) ?? { tests: [], seconds: 0 };
    const unwell = tests.filter(({ result }) => result !== undefined);
    if (tests.length > 0 && unwell.length === 0) console.log(`✔ ${group}: ${tests.length} tests in ${seconds.toFixed(1)} s`);
    if (tests.length === 0 && (groups.length > 0 || status === 0)) fail(`${group} ran no test`);
    for (const { name, warns } of tests) for (const line of warns) console.log(`⚠ ${group}, ${name}: ${line}`);
    for (const { name, result, says } of unwell) fail(`${group}, ${name}: ${result.toLowerCase()}${says.map((line) => `\n    ${line}`).join("")}`);
  }
  if (status !== 0 && red.length === 0) {
    // An error as the compiler and xcodebuild write it: WebKit's own lines in the log say "had an error:" and ", error:".
    const errors = [...new Set(readFileSync(LOG, "utf8").split("\n").filter((line) => /(^|: )error:/.test(line)))];
    fail(`xcodebuild ended with ${status}${errors.slice(0, 20).map((line) => `\n    ${line}`).join("")}`);
  } else if (action === "build-for-testing" && status === 0) console.log("✔ the app, its tools and its tests build");
}

// Each group of the result bundle, its tests with how each ended and what it said, and the seconds of them together.
function results() {
  const { testNodes } = JSON.parse(execFileSync("xcrun", ["xcresulttool", "get", "test-results", "tests", "--compact", "--path", RESULT], { maxBuffer: 1 << 28 }));
  const inside = (node) => [node, ...(node.children ?? []).flatMap(inside)];
  const ofType = (test, ...types) => inside(test).filter(({ nodeType }) => types.includes(nodeType));
  const messages = (test, ...types) => ofType(test, ...types).map(({ name, sourceLocation: at }) =>
    `${at ? `${fromTree(at.filePath)}:${at.lineNumber}: ` : ""}${name}`.replaceAll("\n", "\n    "));
  return testNodes.flatMap(inside).filter(({ nodeType }) => nodeType === "Unit test bundle").map((bundle) => {
    const tests = inside(bundle).filter(({ nodeType }) => nodeType === "Test Case");
    return {
      name: bundle.name,
      // Of a test with arguments Xcode's own number is the first one's alone, so each argument is counted.
      seconds: tests.flatMap((test) => (ofType(test, "Arguments").length > 0 ? ofType(test, "Arguments") : test))
        .reduce((sum, { durationInSeconds = 0 }) => sum + durationInSeconds, 0),
      tests: tests.map((test) => ({
        name: test.name,
        // How the test ended, or one of its arguments, when that is not well.
        result: inside(test).map(({ result }) => result).find((result) => result && !["Passed", "Expected Failure"].includes(result)),
        says: messages(test, "Failure Message", "Skip Message"),
        // An issue that a test records as a warning, and passes.
        warns: messages(test, "Runtime Warning"),
      })),
    };
  });
}

// A file's path in this tree. Xcode writes a tree under /private/tmp by its name /tmp.
function fromTree(path) {
  const tree = `${process.cwd().replace(/^\/private(?=\/(tmp|var)\/)/, "")}/`;
  return path.replace(/^\/private(?=\/(tmp|var)\/)/, "").replace(tree, "");
}

// Runs a script beside this one. Each line of it that begins with ✘ is a failure, and is among the last lines too.
function script(path, args = []) {
  const said = ".build/test-script.log";
  const { status } = spawnSync("/bin/bash", ["-o", "pipefail", "-c", `"$@" 2>&1 | tee ${said}`, "bash", path, ...args], { stdio: "inherit" });
  if (status === 0) return;
  const lines = readFileSync(said, "utf8").split("\n").filter((line) => line.startsWith("✘ "));
  if (lines.length === 0) fail(`${path} ended with ${status}`);
  red.push(...lines.map((line) => line.slice(2)));
}
