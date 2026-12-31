// The scripts and sources of tools/, the Makefile and the scripts of the verify skill, as the rules about them read them:
// which files they are, what of a file is no comment, and the lines that a rule lets stand. The rule about temporary folders,
// scratch.test.mjs, reads the Swift tests and the checks with it too.
import { execFileSync } from "node:child_process";
import { appFiles, lineAt, read } from "./tree.mjs";

export const SKILL = ".claude/skills/verify-qotafolio/bin/";

const skill = execFileSync("git", ["ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", SKILL], { cwd: new URL("../", import.meta.url) })
  .toString().split("\0").filter(Boolean);
export const toolSources = [...appFiles.filter((p) => p === "Makefile" || (p.startsWith("tools/") && !p.endsWith(".md"))), ...skill];

// The language of a file, by its name or its first line: what begins a comment in it, what begins a string, and which
// strings hold more than one line.
export function language(path, text) {
  const first = text.slice(0, text.indexOf("\n"));
  if (/\.py$/.test(path) || /^#!.*python/.test(first)) return { comment: "#", strings: ['"""', "'''", '"', "'"], prose: true };
  if (/\.swift$/.test(path) || /^#!.*swift/.test(first)) return { comment: "//", strings: ['"""', '"'] };
  if (/\.(?:[cm]?js|ts|[chm])$/.test(path)) return { comment: "//", strings: ["`", '"', "'"] };
  return { comment: "#", strings: ['"', "'"], shell: true };
}

// The text with its comments turned to spaces, and a long string of Python's that stands as a statement too, which is prose.
// The other strings stay, because the name of a command is one. A short string ends with its line at the latest.
export function uncommented(path, text) {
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

// The breaches of a rule over these files. `found(path, text)` gives the index of each and what the breach says. `excused`
// is the lines that stay on purpose, each whole: rows of a path, why, and the lines. One that its file does not hold any
// more is a breach too, at the rule's own file.
export function breachesOver(sources, found, excused, rule, table) {
  const lineOf = (text, index) => text.split("\n")[lineAt(text, index) - 1].trim();
  return sources.flatMap((path) => {
    const text = read(path), stays = excused.filter((row) => row.path === path).flatMap((row) => row.lines);
    return found(path, text)
      .filter(({ index }) => !stays.includes(lineOf(text, index)))
      .map(({ index, says }) => `${path}:${lineAt(text, index)} ${says}`);
  }).concat(excused.flatMap(({ path, why, lines }) => {
    const held = sources.includes(path) ? found(path, read(path)).map(({ index }) => lineOf(read(path), index)) : [];
    return lines.filter((line) => !held.includes(line))
      .map((line) => `${rule}:1 excuses a line that ${path} does not hold any more: ${line.slice(0, 80)}. It was there because ${why}. Take it out of ${table}, or write it as it is now.`);
  }));
}
