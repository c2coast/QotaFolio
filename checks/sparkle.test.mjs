// The updater is the one code that imports Sparkle, in either tree. Every other file reaches the updater through
// what it says: Settings' Updates tab, the menu's "Check for Updates…" and Kit's Updating. So a change to how the app
// updates itself is a change to one folder.
import { imports, swiftCode } from "./swift.mjs";
import { appFiles, lineAt, read, report } from "./tree.mjs";

const UPDATER = "app/updates/sparkle/";
const FIX = "Only the updater imports Sparkle. Put the code in app/updates/sparkle/, or read what the updater says.";

const sources = appFiles.filter((p) => p.endsWith(".swift") && !p.startsWith(UPDATER));
report(
  "Sparkle outside the updater",
  sources.length,
  sources.flatMap((p) => {
    const code = swiftCode(read(p));
    return imports(code)
      .filter(({ module }) => module === "Sparkle")
      .map(({ index }) => `${p}:${lineAt(code, index)} imports Sparkle. ${FIX}`);
  }),
);
