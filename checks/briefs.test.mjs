// Of a brief, the record keeps its length alone. What a person's Claude asks of an agent can name his customers, his work
// and his plans, and a store's file is copied into backups that nobody can take back. A post says the length as a number,
// `briefChars`, and the Recorder is handed no text of a brief and nothing worked out from its words.
//
// The rule reads the Recorder's code and its SQL, comments left out. It refuses a name that says it holds a brief, and
// `SessionPost`, whose agents' lines hold what each was asked. And it holds the table `run` to the columns below, by name
// and type, so that a column by an innocent name is a breach too, whatever its type.
import { files, lineAt, read, report } from "./tree.mjs";

const RECORDER = "app/recorder/";
const COLUMNS = {
  turn: "TEXT", agent: "TEXT", conversation: "TEXT", parent: "TEXT", kind: "TEXT", type: "TEXT", workflow: "TEXT",
  background: "INTEGER", opened: "TEXT", whole: "INTEGER", model: "TEXT", effort: "TEXT", startedAt: "REAL", endedAt: "REAL",
  outcome: "TEXT", requests: "INTEGER", first: "INTEGER", last: "INTEGER", input: "INTEGER", written5m: "INTEGER",
  written1h: "INTEGER", read: "INTEGER", output: "INTEGER", answerChars: "INTEGER", parentAtStart: "INTEGER",
  parentAtEnd: "INTEGER", briefChars: "INTEGER",
};
const LENGTH = "Of a brief, the record keeps its length alone. Hand the Recorder `briefChars`, which the post says as a number.";
const TABLE =
  "The table run stays as people's Macs have it, and of a brief it keeps `briefChars` alone. Take the column out. A new fact that is not of a brief's words is a table of its own, by a migration of its own.";

const held = files.filter((p) => p.startsWith(RECORDER) && p.endsWith(".swift") && !p.includes("/tests/"));
let made = 0;
const breaches = held.flatMap((p) => {
  const code = read(p).replace(/\/\/.*$/gm, (comment) => " ".repeat(comment.length));
  const names = [...code.matchAll(/\b(?!briefChars\b)\w*(?:brief|prompt)\w*|\bSessionPost\b/gi)].map((m) => ({
    index: m.index,
    text: `names ${m[0]}. ${LENGTH}`,
  }));
  const columns = [...code.matchAll(/(CREATE TABLE run \()([\s\S]*?)\) STRICT/g)].flatMap((table) => {
    made += 1;
    return [...table[2].matchAll(/[^\s,][^,]*/g)].flatMap((m) => {
      const [name, type] = m[0].trim().split(/\s+/);
      if (Object.hasOwn(COLUMNS, name) && COLUMNS[name] === type) return [];
      return [{ index: table.index + table[1].length + m.index, text: `keeps \`${name} ${type}\` in the table run. ${TABLE}` }];
    });
  });
  const altered = [...code.matchAll(/ALTER TABLE run\b/g)].map((m) => ({ index: m.index, text: `alters the table run. ${TABLE}` }));
  return [...names, ...columns, ...altered].map(({ index, text }) => `${p}:${lineAt(code, index)} ${text}`);
});
if (made !== 1) breaches.push(`${RECORDER} makes the table run ${made} times in SQL that this rule can read, and not once. Write it once, as \`CREATE TABLE run (...) STRICT\`.`);
report("a brief's length alone in the record", held.length, breaches);
