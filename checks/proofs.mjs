// make proofs: what a change calls for beyond make check. It prints each row of checks/proofs.json that names a path
// this branch changes, with the first path that called for it and how many more did.
//
//   make proofs                          the rows for what this branch changes from main
//   node checks/proofs.mjs <path> ...    the rows for these files and folders, before a change as well as after it
import { readFileSync, statSync } from "node:fs";
import { relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { changed } from "./change.mjs";
import { asked, nearest, onMain, project, said } from "./groups.mjs";
import { appFiles } from "./tree.mjs";

const RECIPES = ".claude/skills/verify-qotafolio/features/";
export const table = JSON.parse(readFileSync(new URL("proofs.json", import.meta.url), "utf8"));

// The rows that name one of these paths, each with the paths that called for it. A folder, which ends with a slash,
// calls for the rows of what is in it too.
export function proofsFor(paths) {
  const names = (row, path) => row.paths.some((prefix) => path.startsWith(prefix) || (path.endsWith("/") && prefix.startsWith(path)));
  return table.proofs.map((row) => ({ row, because: paths.filter((path) => names(row, path)) })).filter(({ because }) => because.length > 0);
}

// A path as a person types it, from the repository's root as the table names it.
export function fromRoot(typed) {
  const path = relative(fileURLToPath(new URL("../", import.meta.url)), resolve(typed));
  if (path.startsWith("..")) throw new Error(`${typed} is not in this repository.`);
  return typed.endsWith("/") || statSync(typed, { throwIfNoEntry: false })?.isDirectory() ? `${path}/` : path;
}

// What tools/test runs for these paths, and the groups of the parts they are of.
function tests(paths) {
  const spec = project(), files = paths.flatMap((path) => (path.endsWith("/") ? appFiles.filter((file) => file.startsWith(path)) : [path]));
  const own = [...new Set(paths.flatMap((path) => nearest(path, appFiles, spec)))];
  console.log(`  These paths ask for ${said(asked(files, { spec, was: onMain() }), spec)}.`);
  if (own.length > 0) console.log(`  While you work on them: tools/test ${own.join(" ")}`);
}

function print(found, paths) {
  for (const { row, because } of found) {
    const more = because.length > 1 ? ` and ${because.length - 1} more` : "";
    console.log(`\n${row.changed}${because.length > 0 ? ` (${because[0]}${more})` : ""}`);
    console.log(`  ${row.proof}`);
    if (paths && row === table.proofs[0]) tests(because);
    if (row.recipes) console.log(`  ${row.recipes.length > 1 ? "Recipes" : "Recipe"}: ${row.recipes.map((name) => RECIPES + name).join(", ")}`);
  }
}

if (import.meta.main) {
  const typed = process.argv.slice(2).map(fromRoot);
  const paths = typed.length > 0 ? typed : changed();
  if (!paths) {
    console.log("git finds no commit that this branch shares with main, so this is every row. For the rows of some paths: node checks/proofs.mjs <path> ...");
    print(table.proofs.map((row) => ({ row, because: [] })));
  } else {
    const found = proofsFor(paths);
    const calls = typed.length > 0 ? "these paths call" : "what this branch changes calls";
    console.log(`Beyond make check, ${calls} for${found.length > 0 ? ":" : " no proof."}`);
    print(found, paths);
  }
}
