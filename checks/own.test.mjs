// A provider's folder speaks only of its own provider. tools/new copies the sign-in of the provider a new one
// is like, so a word of that provider left in the copy is a value or a sentence not yet made the new one's.
// A fixture is an answer as it came, and may name anything.
import { existsSync } from "node:fs";
import { FILL } from "../tools/gen-providers.mjs";
import { DATA, files, read, report } from "./tree.mjs";

const typeOf = (folder) => folder[0].toUpperCase() + folder.slice(1);
const inside = files.filter((p) => p.startsWith("providers/") && p.split("/").length > 2);
const folders = [...new Set(inside.map((p) => p.split("/")[1]))].sort();

// A provider's words: its folder's type, its id, its name and its product, as its provider.json says them.
function words(folder) {
  const file = `providers/${folder}/provider.json`;
  let json = {};
  try {
    if (existsSync(new URL(`../${file}`, import.meta.url))) json = JSON.parse(read(file));
  } catch {}
  const said = [typeOf(folder), json.id, json.name, json.product].filter((w) => typeof w === "string" && w.length >= 3 && !w.includes(FILL));
  return [...new Set(said.map((w) => w.toLowerCase()))];
}

// Where a line holds the word, whatever its case, and not as a part of a longer lower-case word.
function named(line, word) {
  const lower = line.toLowerCase();
  for (let at = lower.indexOf(word); at >= 0; at = lower.indexOf(word, at + 1)) {
    if (!/[a-z]/.test(line[at - 1] ?? "") && !/[a-z]/.test(line[at + word.length] ?? "")) return line.slice(at, at + word.length);
  }
  return null;
}

const others = folders.map((folder) => ({ folder, words: words(folder) }));
report(
  "the own words of each provider folder",
  inside.length,
  inside
    .filter((p) => !DATA.test(p))
    .flatMap((p) => {
      const folder = p.split("/")[1];
      return read(p).split("\n").flatMap((line, i) => {
        if (line.includes(FILL)) return [];
        return others.filter((o) => o.folder !== folder).flatMap((o) => {
          const word = o.words.map((w) => named(line, w)).find(Boolean);
          if (!word) return [];
          return [`${p}:${i + 1} names ${word}, which is providers/${o.folder}/. A provider's folder says only its own provider's words and values: write ${typeOf(folder)}'s own, or remove what ${typeOf(folder)} does not need.`];
        });
      });
    }),
);
