// A test runs at every landing, on the owner's Mac, while he works. So it puts nothing on his screen, leaves his
// login Keychain alone, and writes no preferences file into his ~/Library/Preferences.
import { swiftCode } from "./swift.mjs";
import { files, lineAt, read, report } from "./tree.mjs";

const TEST_SOURCE = /(^|\/)[Tt]ests\/.*\.swift$|Tests\.swift$/;

const REFUSED = [
  {
    pattern: /\b(NSWindow\w*|NSPanel|NSStatusBar|NSStatusItem|NSAlert|NSApp|NSApplication|NSWorkspace|XCUIApplication)\b/g,
    fix: "A test puts nothing on screen. Test the value the view is drawn from.",
  },
  {
    pattern: /\b(SecItem\w+|SecKeychain\w*)\b/g,
    fix: "A test leaves the login Keychain alone. Hand the code a store that keeps its items in memory.",
  },
  {
    // The Keychain store reaches the login Keychain without the test naming a SecItem call.
    pattern: /\b(KeychainTokenStore)\b/g,
    fix: "A test leaves the login Keychain alone. Hand the vault InMemoryItemStore instead.",
  },
  {
    pattern: /\b(UserDefaults\.standard|UserDefaults\(\s*\))/g,
    fix: "A test writes no preferences of the test process. Hand the code a UserDefaults whose suite is a path in FileManager.default.temporaryDirectory.",
  },
];

// A suite named by a word is a file in ~/Library/Preferences, and it stays there, empty, after
// removePersistentDomain: DeckPanelTests left one at each run, 2,078 of them by 11 December. A suite named by a
// path is that file, so a test names one in the temporary folder.
const SUITE = /\bUserDefaults\(\s*suiteName:/g;
const SUITE_FIX = "A suite named by a word is a file in ~/Library/Preferences that outlives the test. Name the suite by a path in FileManager.default.temporaryDirectory, and remove the folder when the test ends.";

const sources = files.filter((p) => TEST_SOURCE.test(p));
report(
  "hostless tests",
  sources.length,
  sources.flatMap((p) => {
    const code = swiftCode(read(p));
    const suites = code.includes("temporaryDirectory")
      ? []
      : [...code.matchAll(SUITE)].map((m) => `${p}:${lineAt(code, m.index)} names a suite of UserDefaults outside the temporary folder. ${SUITE_FIX}`);
    return REFUSED.flatMap(({ pattern, fix }) =>
      [...code.matchAll(pattern)].map((m) => `${p}:${lineAt(code, m.index)} uses ${m[1]}. ${fix}`),
    ).concat(suites);
  }),
);
