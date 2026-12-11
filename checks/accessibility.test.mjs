// The reader of panes is the one code in the new tree that calls Accessibility. Every other file reaches iTerm2's
// panes through it, so the permission has one keeper, and a change to how iTerm2 is read is a change to one folder.
import { imports, swiftCode } from "./swift.mjs";
import { files, lineAt, read, report } from "./tree.mjs";

const READER = "app/outside/iterm2/panes/";
const CALLS = /\b(AXUIElement\w*|AXIsProcessTrusted\w*|AXObserver\w*|AXValue\w*|AXError|kAX\w+)\b/g;
const FIX = "Only the reader of panes calls Accessibility. Ask it through PaneSource in app/outside/iterm2/, which the holder is handed.";

const sources = files.filter((p) => p.endsWith(".swift") && !p.startsWith(READER));
report(
  "Accessibility outside the reader of panes",
  sources.length,
  sources.flatMap((p) => {
    const code = swiftCode(read(p));
    const found = [
      ...imports(code)
        .filter(({ module }) => module === "ApplicationServices")
        .map(({ index }) => ({ index, what: `imports ApplicationServices` })),
      ...[...code.matchAll(CALLS)].map((m) => ({ index: m.index, what: `uses ${m[1]}` })),
    ];
    return found.sort((a, b) => a.index - b.index).map(({ index, what }) => `${p}:${lineAt(code, index)} ${what}. ${FIX}`);
  }),
);
