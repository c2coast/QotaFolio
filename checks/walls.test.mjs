import { imports, swiftCode } from "./swift.mjs";
import { files, lineAt, read, report } from "./tree.mjs";
import { walls } from "./walls.mjs";

const wallOf = (path) =>
  walls.filter((wall) => path.startsWith(wall.folder)).sort((a, b) => b.folder.length - a.folder.length)[0];

for (const wall of walls) {
  const held = files.filter((p) => p.endsWith(".swift") && wallOf(p) === wall);
  const breaches = held.flatMap((p) => {
    const code = swiftCode(read(p));
    const refused = imports(code)
      .filter(({ module }) => !wall.imports.includes(module))
      .map(({ module, index }) => ({
        index,
        text: `imports ${module}. ${wall.folder} may import only ${wall.imports.join(", ")}. ${wall.importFix}`,
      }));
    for (const { call, pattern, fix } of wall.calls) {
      for (const m of code.matchAll(pattern)) refused.push({ index: m.index, text: `uses ${call}. ${fix}` });
    }
    return refused.sort((a, b) => a.index - b.index).map(({ index, text }) => `${p}:${lineAt(code, index)} ${text}`);
  });
  report(`the wall of ${wall.folder}`, held.length, breaches);
}

// A Swift file with no wall is fenced by nothing, and no breach says so. So every Swift file of the new tree has a wall.
// A tool is the one kind that has none: a program that a session runs by hand, which no code imports and which reads
// the Mac on purpose.
const UNWALLED = ["tools/"];
const swift = files.filter((p) => p.endsWith(".swift"));
report(
  "every Swift file has a wall, which",
  swift.length,
  swift
    .filter((p) => !wallOf(p) && !UNWALLED.some((prefix) => p.startsWith(prefix)))
    .map((p) => `${p}:1 has no wall. Add a row for its folder to checks/walls.mjs, or to the walls-*.mjs of its part, with the modules it may import and the calls it may not make.`),
);
