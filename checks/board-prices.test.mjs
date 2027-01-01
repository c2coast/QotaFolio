// The board prices an agent from board/vendor/prices/prices.json, and the app prices the same model from ListPrice.swift.
// Where both name a model they say one price, or the estimate of a work and what the work took would be in two units.
import { lineAt, read, report } from "./tree.mjs";

const SWIFT = "kit/engine/price/ListPrice.swift";
const BOARD = "board/vendor/prices/prices.json";
const text = read(SWIFT);
const { models, newest } = JSON.parse(read(BOARD));
const number = String.raw`\s*([\d.]+)\s*`;
const rows = [...text.matchAll(new RegExp(`"claude-([\\w-]+)": ListPrice\\(${[number, number, number, number, number].join(",")}\\)`, "g"))];
const inSwift = new Map(rows.map((m) => [m[1], { at: lineAt(text, m.index), kinds: m.slice(2).map(Number) }]));

report(
  "one price of a model in the app and in the board, which",
  rows.length,
  [
    ...(rows.length ? [] : [`${SWIFT}:1 has no row that this rule can read. Write its rows as "claude-<model>": ListPrice(input, written5m, written1h, read, output), or teach checks/board-prices.test.mjs the new form.`]),
    ...[...inSwift].flatMap(([name, { at, kinds }]) => {
      const row = models[name];
      if (!row) return [`${SWIFT}:${at} prices ${name}, and ${BOARD} does not. Add the model there.`];
      const board = [row.input, row.write, row.writeHour, row.read, row.output];
      return board.every((n, i) => n === kinds[i]) ? [] : [`${SWIFT}:${at} prices ${name} at ${kinds.join(", ")}, and ${BOARD} at ${board.join(", ")}. Look at Anthropic's list, and put the one that is wrong right.`];
    }),
    ...Object.values(newest).filter((name) => !inSwift.has(name)).map((name) => `${BOARD}:1 names ${name} the newest of its family, and ${SWIFT} has no price for it. Add the model there.`),
  ],
);
