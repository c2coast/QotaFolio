// A test runs at every landing, on the owner's Mac, while he works. So it puts nothing on his screen, leaves his
// login Keychain alone, and writes no preferences file into his ~/Library/Preferences.
//
// The tests link the app's framework, so a test can name every type of the app, the ones that reach the Mac too. Such
// a type does it without the test naming a call of AppKit's, so each is refused here by its own name. A new type of the
// framework that puts something on screen, takes a key or the mouse, asks macOS or a server, or keeps a preference in
// UserDefaults.standard unless it is handed another store, is a new name in one of the lists below.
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
    pattern: /\b((?:MenuBarPanel(?:Controller)?|SettingsWindowPresenter|AppKitStatusItemSurface|WorkspaceBrowserOpener|UserNotificationAlertCenter|Updater)\b|DeckHolder(?:\.init)?\(\s*page:)/g,
    fix: "It is the app's own way onto the screen: the panel, Settings' window, the menu bar, the browser, a banner, Sparkle's updater, or the holder with real Decks. Hand the code a stand-in for its protocol, or test the value it shows.",
  },
  {
    pattern: /(\bHotKeyCenter\b|\.activate\s*(?:\(\s*onPress:|\{)|\bPanelDismissalMonitor\b)/g,
    fix: "It takes a key of the whole Mac, or watches the person's mouse and keyboard. Test the shortcut or the edge as a value.",
  },
  {
    pattern: /\b(LivePanes|PaneAccess|HealthActions\.app)\b/g,
    fix: "It reads iTerm2, or asks the person for Accessibility. Hand the code a PaneSource, or actions, written by hand.",
  },
  {
    pattern: /\b(CancellableURLSessionTransport)\b/g,
    fix: "It asks the provider's own server. Hand the code a transport that answers as the test says.",
  },
  {
    pattern: /\b(UserDefaults\.standard|UserDefaults\(\s*\))/g,
    fix: "A test writes no preferences of the test process. Hand the code a UserDefaults whose suite is a path in FileManager.default.temporaryDirectory.",
  },
];

// A suite named by a word is a file in ~/Library/Preferences, and it stays there, empty, after
// removePersistentDomain: DeckPanelTests left one at each run, 2,078 of them by 11 December. A suite named by a
// path is that file, so a test names one in the temporary folder: the suite's argument is a URL's `.path`, in a file
// that names the temporary folder. Each call is read, so a file that keeps a store in the temporary folder still
// cannot name a suite by a word.
const SUITE = /\bUserDefaults\(\s*suiteName:/g;

// The argument of the call whose `suiteName:` ends at `from`, up to its closing parenthesis.
function argument(code, from) {
  let depth = 1;
  for (let i = from; i < code.length; i++) {
    if (code[i] === "(") depth++;
    if (code[i] === ")" && --depth === 0) return code.slice(from, i).trim();
  }
  return "";
}

const SUITE_FIX = "A suite named by a word is a file in ~/Library/Preferences that outlives the test. Name the suite by a path in FileManager.default.temporaryDirectory, and remove the folder when the test ends.";

// The framework's types that keep a preference in UserDefaults.standard unless they are handed a store.
const KEEPER = /\b(AlertDeliverer|AlertPreferences|AppearancePreferences|StripPreferences|GlobalShortcutStore)(?:\.init)?\(/g;
const KEEPER_FIX = "It then keeps its preference in UserDefaults.standard, the test process's own file in ~/Library/Preferences. Hand it defaults: a UserDefaults whose suite is a path in FileManager.default.temporaryDirectory.";

// Whether a call's argument hands it a store of its own. The arguments of a call inside it are not its own.
function handsStore(argument) {
  let own = argument;
  for (let inner = ""; inner !== own; ) [inner, own] = [own, own.replace(/\([^()]*\)/g, "")];
  return /\bdefaults:\s*(?!\.standard\b)\S/.test(own);
}

const sources = files.filter((p) => TEST_SOURCE.test(p));
report(
  "hostless tests",
  sources.length,
  sources.flatMap((p) => {
    const code = swiftCode(read(p));
    const temporary = code.includes("temporaryDirectory");
    const suites = [...code.matchAll(SUITE)]
      .filter((m) => !(temporary && /\.path$/.test(argument(code, m.index + m[0].length))))
      .map((m) => `${p}:${lineAt(code, m.index)} names a suite of UserDefaults outside the temporary folder. ${SUITE_FIX}`);
    const keepers = [...code.matchAll(KEEPER)]
      .filter((m) => !handsStore(argument(code, m.index + m[0].length)))
      .map((m) => `${p}:${lineAt(code, m.index)} makes ${m[1]} with no defaults of its own. ${KEEPER_FIX}`);
    return REFUSED.flatMap(({ pattern, fix }) =>
      [...code.matchAll(pattern)].map((m) => `${p}:${lineAt(code, m.index)} uses ${m[1]}. ${fix}`),
    ).concat(suites, keepers);
  }),
);
