// What Claude reads of work, done or planned, is percent of a person's limits. The engine's unit of work is a dollar at the
// list's price, which the person does not pay, so no string of the engine says one. kit/engine/price/ holds that unit, and
// it says no sentence at all.
import { swiftStrings } from "./swift.mjs";
import { files, lineAt, read, report } from "./tree.mjs";

const PRICE = "kit/engine/price/";
const ENGINE = [PRICE, "kit/engine/fit/", "kit/engine/estimates/"];
const engine = files.filter((p) => p.endsWith(".swift") && !p.includes("/tests/") && ENGINE.some((folder) => p.startsWith(folder)));
const find = (path, text, pattern, fix) => [...text.matchAll(pattern)].map((m) => `${path}:${lineAt(text, m.index)} ${fix(m)}`);
report(
  "the words of the engine, which",
  engine.length,
  engine.flatMap((p) => {
    const said = swiftStrings(read(p));
    return [
      ...find(p, said, /\$|\bdollars?\b/gi, (m) => `says "${m[0]}" in a text. An answer says percents of the person's limits. Turn the work into percent with PointsTaken, and say that.`),
      // Two words with a space between them are a sentence's. A model's name and a code word are one word.
      ...(p.startsWith(PRICE) ? find(p, said, /[A-Za-z]+ [A-Za-z]+/g, (m) => `says "${m[0]}". ${PRICE} is arithmetic and words nothing. Say it in kit/engine/fit/.`) : []),
    ];
  }),
);
