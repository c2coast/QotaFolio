// What every generator of design/tokens.json shares: the file's name, how a token says its looks, and the plain
// refusals of a token that is not one of its shapes.
export const TOKENS = "design/tokens.json";

export const fail = (path, message) => {
  throw new Error(`${TOKENS}: ${path.join(".")} ${message}`);
};

export const FOUR = ["light", "lightIncreased", "dark", "darkIncreased"];
const SHAPES = [
  { keys: ["value"], four: () => null },
  { keys: ["plain", "increased"], four: (v) => [v.plain, v.increased, v.plain, v.increased] },
  { keys: ["light", "dark"], four: (v) => [v.light, v.light, v.dark, v.dark] },
  { keys: FOUR, four: (v) => FOUR.map((k) => v[k]) },
];

export function looks(token, path) {
  const keys = Object.keys(token).filter((k) => !["why", "unit", "reduceTransparency"].includes(k));
  const shape = SHAPES.find((s) => s.keys.length === keys.length && s.keys.every((k) => keys.includes(k)));
  if (!shape) fail(path, `varies over ${keys.join(", ") || "nothing"}. A token is a value, plain and increased, light and dark, or ${FOUR.join(", ")}.`);
  return shape.four(token) ?? token.value;
}

export const number = (n, path) => {
  if (typeof n !== "number" || !Number.isFinite(n)) fail(path, `is ${JSON.stringify(n)}, which is not a number.`);
  return String(n);
};

export const weight = (n, path) => {
  if (typeof n !== "number" || n < 0 || n > 1) fail(path, `has the weight ${JSON.stringify(n)}. A weight runs from 0 to 1.`);
  return String(n);
};

