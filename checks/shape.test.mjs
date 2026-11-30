// A provider is a folder with fixed names, so tools/gen can find every part of it and nobody edits a shared
// list to add one. Each folder of providers/ holds exactly these, and providers/ holds nothing else.
import { files, report } from "./tree.mjs";

const HOLDS = ["provider.json", "request.swift", "parse.swift", "fixtures/", "signin/", "mark.xcassets/"];
const LIST = `${HOLDS.slice(0, -1).join(", ")} and ${HOLDS.at(-1)}`;

const inside = files.filter((p) => p.startsWith("providers/")).map((p) => p.split("/"));
const folders = [...new Set(inside.filter((s) => s.length > 2).map((s) => s[1]))].sort();

report(
  "the shape of a provider folder",
  inside.length,
  [
    ...inside
      .filter((s) => s.length === 2)
      .map((s) => `${s.join("/")}:1 is not a provider's folder. providers/ holds one folder for each provider, and nothing else.`),
    ...folders.flatMap((folder) => {
      const entries = new Set(inside.filter((s) => s.length > 2 && s[1] === folder).map((s) => (s.length > 3 ? `${s[2]}/` : s[2])));
      return [
        ...[...entries]
          .filter((entry) => !HOLDS.includes(entry))
          .sort()
          .map((entry) => `providers/${folder}/${entry}:1 is not one of the files a provider folder holds: ${LIST}. Move the code or the data into one of them.`),
        ...HOLDS.filter((name) => !entries.has(name)).map((name) => `providers/${folder}/${name}:1 is missing. A provider folder holds ${LIST}.`),
      ];
    }),
  ],
);
