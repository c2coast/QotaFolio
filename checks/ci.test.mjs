// .ci.toml says which stacks of the landing check read each path. The landing check runs every stack for a path
// that no prefix matches, unless the path is prose, which then no stack reads. So a new top-level folder with no
// prefix lands, slowly, and no stack reads its markdown. A folder's prefix says on purpose what reads it.
//
// A rule of checks/ is a node test, so a path that a rule reads lists node. Without it a change to that path alone
// lands with no rule run on it. The rules read every folder, because one of them asks which folders a branch changed,
// and they read the sources of the tools, the Makefile among them.
import { toolSources } from "./scripts.mjs";
import { appFiles, lineAt, read, report } from "./tree.mjs";

const TABLE = ".ci.toml";
const text = read(TABLE);
const prefixes = [...text.matchAll(/^"([^"]*)"\s*=/gm)].map((m) => m[1]);
const folders = [...new Set(appFiles.filter((p) => p.includes("/")).map((p) => p.slice(0, p.indexOf("/") + 1)))].sort();
const paths = lineAt(text, Math.max(0, text.indexOf("[paths]")));
report(
  "every top-level folder has a prefix in .ci.toml, which",
  folders.length,
  folders
    .filter((folder) => !prefixes.some((prefix) => folder.startsWith(prefix)))
    .map((folder) => `${TABLE}:${paths} has no prefix for ${folder}. Add "${folder}" with the stacks that read it: node, because the rules of checks/ read every folder, swift if the app's build or a Swift test reads it, and shell if tools/tests/test-start.sh reads it.`),
);

const rows = [...text.matchAll(/^"([^"]*)"\s*=\s*\[([^\]]*)\]/gm)].map((m) => ({ prefix: m[1], stacks: m[2], line: lineAt(text, m.index) }));
const rowOf = (path) => rows.filter((row) => path.startsWith(row.prefix)).sort((a, b) => b.prefix.length - a.prefix.length)[0];
const ruled = new Set([...rows.filter((row) => row.prefix.endsWith("/")), ...toolSources.map(rowOf).filter(Boolean)]);
report(
  "every path that a rule of checks/ reads lists node in .ci.toml, which",
  ruled.size,
  [...ruled]
    .filter((row) => !/"node"/.test(row.stacks))
    .map((row) => `${TABLE}:${row.line} gives "${row.prefix}" no node, and a rule of checks/ reads it, so a change to it alone lands with no rule run on it. Add "node" to its list.`),
);
