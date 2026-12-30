// .ci.toml says which stacks of the landing check read each path. The landing check runs every stack for a path
// that no prefix matches, unless the path is prose, which then no stack reads. So a new top-level folder with no
// prefix lands, slowly, and its markdown is read by nothing. A folder's prefix says on purpose what reads it.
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
    .filter((folder) => !prefixes.some((prefix) => folder.startsWith(prefix) || prefix.startsWith(folder)))
    .map((folder) => `${TABLE}:${paths} has no prefix for ${folder}. Add "${folder}" with the stacks that read it: node if a rule of checks/ reads the folder, swift if it holds Swift, shell if tools/tests/test-start.sh reads it, and [] if nothing does.`),
);
