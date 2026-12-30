// The reader of panes is the one code in the new tree that calls Accessibility. Every other file reaches iTerm2's
// panes through it, so the permission has one keeper, and a change to how iTerm2 is read is a change to one folder.
import { imports, swiftCode } from "./swift.mjs";
import { appFiles, files, lineAt, read, report } from "./tree.mjs";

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

// The permission's answer can be held, for tools/views alone, whose pictures must not depend on the terminal that runs it.
// In the app a held yes would show the person a permission that macOS never gave. no-stage.sh cannot refuse a release that
// carries it, because its name is in no string of the binary. So it is declared under #if DEBUG, which a release leaves
// out, and one file sets it.
const KEEPER = "app/outside/iterm2/panes/Access.swift";
const HOLDER = "tools/views.swift";
const DEBUG_ONLY = /#if DEBUG\b[\s\S]*?(?=#else|#elseif|#endif)/g;

const holders = appFiles.filter((p) => p.endsWith(".swift") && p !== HOLDER);
report(
  "the permission's held answer outside tools/views",
  holders.length,
  holders.flatMap((p) => {
    const code = swiftCode(read(p));
    if (p !== KEEPER) {
      return [...code.matchAll(/\bPaneAccess\s*\.\s*held\b/g)].map(
        (m) => `${p}:${lineAt(code, m.index)} uses PaneAccess.held. Only ${HOLDER} holds the permission's answer. Read PaneAccess.isAllowed, which asks macOS.`,
      );
    }
    const shipped = code.replace(DEBUG_ONLY, (part) => part.replace(/[^\n]/g, " "));
    return [...shipped.matchAll(/\bheld\b/g)].map(
      (m) => `${p}:${lineAt(shipped, m.index)} names the held answer outside #if DEBUG, so a release would carry it. Put it inside.`,
    );
  }),
);
