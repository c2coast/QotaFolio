// tools/new writes a FILL where a new provider's value is still to be written, and says there what to write.
// A folder that holds one is not finished, so the check names each FILL with its words.
import { FILL } from "../tools/gen-providers.mjs";
import { files, read, report } from "./tree.mjs";

const inside = files.filter((p) => p.startsWith("providers/"));
report(
  "no FILL left in a provider folder",
  inside.length,
  inside.flatMap((p) =>
    read(p).split("\n").flatMap((line, i) => {
      const at = line.indexOf(FILL);
      if (at < 0) return [];
      const what = line.slice(at + FILL.length).replace(/\s*(-->|\*\/).*$/, "").replace(/["\s,)\]}]*$/, "").trim();
      return [`${p}:${i + 1} is not filled in: ${what}`];
    }),
  ),
);
