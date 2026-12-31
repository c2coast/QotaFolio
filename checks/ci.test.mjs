// .ci.toml says which stacks of the landing check read each path. The landing check runs every stack for a path
// that no prefix matches, unless the path is prose, which then no stack reads. So a new top-level folder with no
// prefix lands, slowly, and no stack reads its markdown. A folder's prefix says on purpose what reads it.
//
// A rule of checks/ is a node test, so a path that a rule reads lists node. Without it a change to that path alone
// lands with no rule run on it. The rules read every folder, because several look for Swift files wherever they are and
// proofs.json names folders that must exist. They read the Makefile, the two project files and this table too.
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

// The files that no rule reads. Every other row lists node, or a wider row over it does: the landing check adds up the
// stacks of every prefix that matches a path.
const UNREAD = ["LICENSE", ".gitignore", ".mcp.json", "buildServer.json", ".worktreeinclude"];
const rows = [...text.matchAll(/^"([^"]*)"\s*=\s*\[([^\]]*)\]/gm)].map((m) => ({ prefix: m[1], node: m[2].includes('"node"'), line: lineAt(text, m.index) }));
const ruled = rows.filter((row) => !UNREAD.includes(row.prefix));
report(
  "every row of .ci.toml but those of the files that no rule reads lists node, which",
  ruled.length,
  ruled
    .filter((row) => !rows.some((wider) => wider.node && row.prefix.startsWith(wider.prefix)))
    .map((row) => `${TABLE}:${row.line} gives "${row.prefix}" no node, so a change to it alone lands with no rule of checks/ run on it. Add "node" to its list. If no rule reads that path, name it in UNREAD of checks/ci.test.mjs.`),
);
