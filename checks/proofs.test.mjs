// checks/proofs.json says what proves a change, by the paths it touches, and `make proofs` prints its rows. A row
// whose folder has moved is never printed, a recipe that is gone sends a session to nothing, and a recipe that no row
// names is a proof no change is ever sent to. None of them says so. So the table is held to the tree.
import assert from "node:assert/strict";
import { existsSync, readdirSync } from "node:fs";
import { test } from "node:test";
import { proofsFor, table } from "./proofs.mjs";
import { appFiles, lineAt, read, report } from "./tree.mjs";

const TABLE = "checks/proofs.json";
const RECIPES = ".claude/skills/verify-qotafolio/features/";
const text = read(TABLE);
const at = (word) => `${TABLE}:${lineAt(text, Math.max(0, text.indexOf(`"${word}"`)))}`;

const breaches = [];
for (const row of table.proofs) {
  for (const path of row.paths) {
    if (!appFiles.some((file) => file.startsWith(path))) {
      breaches.push(`${at(path)} names ${path}, and no file is under it. Name the path that the row's proof is for, as it is now.`);
    }
  }
  for (const recipe of row.recipes ?? []) {
    if (!existsSync(new URL(`../${RECIPES}${recipe}`, import.meta.url))) {
      breaches.push(`${at(recipe)} names the recipe ${recipe}, and ${RECIPES} holds no such file. Name the recipe as it is now, or take it out of the row.`);
    }
  }
}
const named = new Set(table.proofs.flatMap((row) => row.recipes ?? []));
for (const recipe of readdirSync(new URL(`../${RECIPES}`, import.meta.url))) {
  if (recipe.endsWith(".md") && recipe !== "README.md" && !named.has(recipe)) {
    breaches.push(`${TABLE}:1 has no row for the recipe ${recipe}. Add it to the row of the paths whose change it proves, or add that row.`);
  }
}
report("the table of proofs", table.proofs.length, breaches);

test("a path calls for each row that names it, a folder for the rows inside it too, and a path no row names for none", () => {
  const recipes = (path) => proofsFor([path]).flatMap(({ row }) => row.recipes ?? []);
  assert.deepEqual(recipes("app/outside/claude-code/Link.swift"), ["room.md", "uninstall.md"]);
  assert.deepEqual(recipes("app/outside/"), ["deck-window.md", "room.md", "uninstall.md"]);
  assert.deepEqual(proofsFor(["LICENSE"]), []);
});
