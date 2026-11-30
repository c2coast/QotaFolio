// The app opens a page, a pane of System Settings or another app through one edge, BrowserOpening, so a
// lane's stage prints what a press would open and the owner's screen shows nothing he did not start. A
// view opens through SwiftUI's openURL, which the runtime points at the edge. Only the Mac's own browser,
// WorkspaceBrowserOpener, asks the workspace to open anything. The rule reads the whole app, the old tree
// too, because the views that open pages are in it.
import { swiftCode } from "./swift.mjs";
import { appFiles, lineAt, read, report } from "./tree.mjs";

const EDGE = "app/signin/system/SystemDependencies.swift";
const CALLS = /\bNSWorkspace\s*\.\s*shared\s*\.\s*(open\w*)\s*\(/g;
const FIX = "Open it through the browser edge: a view calls @Environment(\\.openURL), and other code is handed a BrowserOpening.";

const sources = appFiles.filter((p) => p.endsWith(".swift") && p !== EDGE);
report(
  "the workspace opens nothing past the browser edge",
  sources.length,
  sources.flatMap((p) => {
    const code = swiftCode(read(p));
    return [...code.matchAll(CALLS)].map((m) => `${p}:${lineAt(code, m.index)} calls NSWorkspace.shared.${m[1]}. ${FIX}`);
  }),
);
