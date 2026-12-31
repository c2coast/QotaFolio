// What the app keeps of an estimate, and what it may do with a layout. A Claude lays out somebody's work: its names, its
// tickets, its paths. The record keeps numbers of it and Claude Code's own words, in a table that a released app has made on
// people's Macs and that nobody can take back.
//
// - The table `estimate` keeps the six columns below, by name and type, and no other. What `said` and `took` hold inside is Kit's, and
//   KeptEstimateTests lays out a work of made-up words and finds none of them there.
// - The app measures no file that a layout names, and opens none. A folder on the Desktop, in Documents or in Downloads would make macOS ask the
//   person whether QotaFolio may read it. Claude Code has that right already, so whoever asks for the estimate measures, and says
//   the sizes with it. A layout is a `Takeoff` and its files are `NamedFiles`, and no code but Kit's and the tools' takes either. Kit's reaches no file: kit's
//   wall holds that for FileManager, and this rule for the other ways.
import { swiftCode } from "./swift.mjs";
import { appFiles, lineAt, read, report } from "./tree.mjs";

const swift = appFiles.filter((p) => p.endsWith(".swift") && !p.includes("/tests/"));
const find = (p, code, pattern, fix) => [...code.matchAll(pattern)].map((m) => `${p}:${lineAt(code, m.index)} ${fix(m)}`);

const RECORDER = "app/recorder/";
const COLUMNS = {
  number: "INTEGER PRIMARY KEY AUTOINCREMENT", at: "REAL NOT NULL", loop: "TEXT", said: "TEXT NOT NULL", overAt: "REAL", took: "TEXT",
};
const TABLE =
  "The table estimate stays as people's Macs have it: number, at, loop, said, overAt and took. A new number of an estimate goes into the JSON of `said` or `took`, with a new version of its form when an older build cannot read it. Anything else is a table of its own, by a migration of its own.";

const recorder = swift.filter((p) => p.startsWith(RECORDER));
let made = 0;
const kept = recorder.flatMap((p) => {
  const code = read(p).replace(/\/\/.*$/gm, (comment) => " ".repeat(comment.length));
  const columns = [...code.matchAll(/(CREATE TABLE estimate \()([\s\S]*?)\) STRICT/g)].flatMap((table) => {
    made += 1;
    const found = [...table[2].matchAll(/[^\s,][^,]*/g)].map((m) => ({ index: table.index + table[1].length + m.index, words: m[0].trim().split(/\s+/) }));
    const missing = Object.keys(COLUMNS).filter((name) => !found.some(({ words }) => words[0] === name));
    return [
      ...found
        .filter(({ words: [name, ...type] }) => COLUMNS[name] !== type.join(" "))
        .map(({ index, words }) => `${p}:${lineAt(code, index)} keeps \`${words.join(" ")}\` in the table estimate. ${TABLE}`),
      ...missing.map((name) => `${p}:${lineAt(code, table.index)} leaves \`${name}\` out of the table estimate. ${TABLE}`),
    ];
  });
  return [...columns, ...find(p, code, /ALTER TABLE estimate\b/g, () => `alters the table estimate. ${TABLE}`)];
});
if (made !== 1) kept.push(`${RECORDER} makes the table estimate ${made} times in SQL that this rule can read, and not once. Write it once, as \`CREATE TABLE estimate (...) STRICT\`.`);
report("the six columns of an estimate", recorder.length, kept);

const MEASURED = "Whoever asks for an estimate measures the files and says their sizes in `files`, as tools/estimate --hub does.";
const app = swift.filter((p) => p.startsWith("app/") || p.startsWith("Sources/"));
const kit = swift.filter((p) => p.startsWith("kit/"));
report("no file of a layout in the app's hands", app.length + kit.length, [
  ...app.flatMap((p) =>
    find(p, swiftCode(read(p)), /\b(Takeoff|NamedFiles)\b/g, (m) => `names ${m[1]}, which holds the paths of somebody's work. The app hands Kit the request as it came and gets a text back: take an EstimateAsk. ${MEASURED}`),
  ),
  ...kit.flatMap((p) =>
    find(
      p, swiftCode(read(p)), /\bcontentsOf(?:File)?\s*:|\bcontents\s*\(\s*at|\bFileHandle\b|\bInputStream\b|\bresourceValues\b|\bcheckResourceIsReachable\b|\b(?:l?stat|f?open|access)\s*\(/g,
      (m) => `reaches a file with ${m[0].replace(/\s*[:(].*$/, "")}. kit is pure, and a path that it holds is of somebody's work. ${MEASURED}`,
    ),
  ),
]);
