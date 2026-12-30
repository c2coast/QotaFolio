// make proofs: what a change calls for beyond make check. It prints each row of checks/proofs.json that names a path
// this branch changes, with the first path that called for it and how many more did.
//
//   make proofs                          the rows for what this branch changes from main
//   node checks/proofs.mjs <path> ...    the rows for these paths
//   node checks/proofs.mjs --all         every row
import { readFileSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { changed } from "./change.mjs";

const RECIPES = ".claude/skills/verify-qotafolio/features/";
export const table = JSON.parse(readFileSync(new URL("proofs.json", import.meta.url), "utf8"));

// The rows that name one of these paths, each with the paths that called for it.
export function proofsFor(paths) {
  return table.proofs
    .map((row) => ({ row, because: paths.filter((path) => row.paths.some((prefix) => path.startsWith(prefix))) }))
    .filter(({ because }) => because.length > 0);
}

function print(found) {
  for (const { row, because } of found) {
    const more = because.length > 1 ? ` and ${because.length - 1} more` : "";
    console.log(`\n${row.changed}${because.length > 0 ? ` (${because[0]}${more})` : ""}`);
    console.log(`  ${row.proof}`);
    if (row.recipes) console.log(`  ${row.recipes.length > 1 ? "Recipes" : "Recipe"}: ${row.recipes.map((name) => RECIPES + name).join(", ")}`);
  }
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  const asked = process.argv.slice(2);
  const every = table.proofs.map((row) => ({ row, because: [] }));
  if (asked.includes("--all")) {
    print(every);
  } else {
    const paths = asked.length > 0 ? asked : changed();
    if (!paths) {
      console.log("git finds no commit that this branch shares with main, so this is every row. For the rows of some paths: node checks/proofs.mjs <path> ...");
      print(every);
    } else {
      const found = proofsFor(paths);
      console.log(
        found.length > 0
          ? `Beyond make check, ${asked.length > 0 ? "these paths call" : "what this branch changes calls"} for:`
          : `Beyond make check, ${asked.length > 0 ? "these paths call" : "what this branch changes calls"} for no proof.`,
      );
      print(found);
    }
  }
}
