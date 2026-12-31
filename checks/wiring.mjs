// Reads that a line stands in a function, for a rule about parts that are put together where no test runs: one part works
// and is tested, the next one too, and the line that joins them is held by nothing else. It reads the names and the order
// of the words, so a line it does not know is a breach even when it does the same.
import { swiftCode } from "./swift.mjs";
import { lineAt, read, report } from "./tree.mjs";

// The body of the function that this line opens, in code, with where it starts.
function body(code, opening) {
  const at = code.indexOf(`${opening} {`);
  if (at < 0) return null;
  const open = at + opening.length + 1;
  let depth = 0;
  for (let i = open; i < code.length; i++) {
    if (code[i] === "{") depth++;
    if (code[i] === "}" && --depth === 0) return { at, text: code.slice(open, i) };
  }
  return null;
}

const bare = (text) => text.replace(/\s+/g, "");

// Each part is a file, the opening of a function in it, the line it needs and what to do when the line is gone. `where`
// says what the functions do, for a breach that finds none of that name.
export function wiring({ name, rule, parts, where }) {
  report(
    name,
    new Set(parts.map(({ path }) => path)).size,
    parts.flatMap(({ path, within, needs, fix }) => {
      const code = swiftCode(read(path));
      const found = body(code, within);
      if (!found) return [`${path}:1 has no \`${within}\`, where ${where}. Point this rule, ${rule}, at where it does now.`];
      return bare(found.text).includes(bare(needs)) ? [] : [`${path}:${lineAt(code, found.at)} does not say \`${needs}\` in this function. ${fix}`];
    }),
  );
}
