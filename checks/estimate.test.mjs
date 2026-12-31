// The engine that estimates a body of work keeps each decision in one place, because two places come to differ and an
// answer of theirs reads the same.
//
// - A layout is read in kit/engine/takeoff/ alone. A second reader would take what the first refuses, or lose a field that
//   it knows. So no other file of the new tree names the layout's own fields as JSON, or decodes a `Takeoff`.
// - Ladder.swift alone chooses which evidence sizes a line. Elsewhere nobody takes the mean of past agents, or weighs what the
//   agents of a line took against what was said of them.
// - What Claude reads is percent of a person's limits. The engine's unit of work is a dollar at the list's price, which the
//   person does not pay, so no string of the engine says one. kit/engine/price/ holds that unit, and it says no sentence
//   at all.
import { swiftCode, swiftStrings } from "./swift.mjs";
import { files, lineAt, read, report } from "./tree.mjs";

const swift = files.filter((p) => p.endsWith(".swift") && !p.includes("/tests/"));
const find = (path, text, pattern, fix) => [...text.matchAll(pattern)].map((m) => `${path}:${lineAt(text, m.index)} ${fix(m)}`);

const READER = "kit/engine/takeoff/";
const others = swift.filter((p) => !p.startsWith(READER));
report(
  "one reader of a layout, which",
  others.length,
  others.flatMap((p) => [
    ...find(p, read(p), /"(?:leftOut|carries|arrive)"/g, (m) => `names the layout's field ${m[0]}. ${READER} alone reads a layout. Take a Takeoff, and ask it.`),
    ...find(p, swiftCode(read(p)), /\bTakeoff\s*:[^{]*\bDecodable\b|\bdecode\(\s*Takeoff\b/g, () => `decodes a Takeoff. ${READER} alone reads a layout, with a refusal for each thing it cannot read. Make one with Takeoff(json:).`),
  ]),
);

const LADDER = "kit/engine/rates/Ladder.swift";
const MEAN = "kit/engine/rates/UsualAgent.swift";
const beside = swift.filter((p) => p !== LADDER && p !== MEAN);
report(
  "one place that chooses what sizes a line, which",
  beside.length,
  beside.flatMap((p) =>
    find(p, swiftCode(read(p)), /\bsaidBefore\b|\bUsualAgent\s*\(/g, (m) =>
      `${m[0] === "saidBefore" ? "weighs what agents took against what was said" : "takes a usual agent by itself"}. ${LADDER} alone chooses what sizes a line. Ask it with Ladder.usual, Ladder.oneMore or Ladder.requests, and put a new kind of evidence there.`),
  ),
);

const PRICE = "kit/engine/price/";
const ENGINE = ["kit/engine/takeoff/", "kit/engine/rates/", PRICE, "kit/engine/estimate/", "kit/engine/fit/"];
const engine = swift.filter((p) => ENGINE.some((folder) => p.startsWith(folder)));
report(
  "the words of the engine, which",
  engine.length,
  engine.flatMap((p) => {
    const said = swiftStrings(read(p));
    return [
      ...find(p, said, /\$|\bdollars?\b/gi, (m) => `says "${m[0]}" in a text. An answer says percents of the person's limits. Turn the work into percent with PointsTaken, and say that.`),
      // Two words with a space between them are a sentence's. A model's name and a code word are one word.
      ...(p.startsWith(PRICE) ? find(p, said, /[A-Za-z]+ [A-Za-z]+/g, (m) => `says "${m[0]}". ${PRICE} is arithmetic and words nothing. Say it in kit/engine/estimate/.`) : []),
    ];
  }),
);
