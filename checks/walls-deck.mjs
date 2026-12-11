// The walls of the Deck's folders: its host, which draws the page, its proof, and its window's rules, with the walls of
// iTerm2's rules that the window reads. walls.mjs puts them among the other walls.

// What the window's rules and iTerm2's rules may not reach: they are pure. They take the time, the screen, the
// window list and the mouse as values the app reads. A window, a panel, a screen and an event are the app's.
const rules = (who) => [
  { call: "a clock", pattern: /\bDate\s*\(\s*\)|\bDate\.now\b|\b(Continuous|Suspending)Clock\b|\bDispatchTime\b|\bCACurrentMediaTime\b|\bmach_\w*time\w*|\bsystemUptime\b|\bTimer\b/g, fix: `${who} is pure. It takes the time as a Duration from the caller.` },
  { call: "Process", pattern: /\bProcess\b|\bposix_spawn\w*/g, fix: `${who} is pure. The app runs programs and hands it the result.` },
  { call: "FileManager", pattern: /\bFileManager\b/g, fix: `${who} is pure. The app reads files and hands it the values.` },
  { call: "URLSession", pattern: /\bURLSession\w*/g, fix: `${who} is pure. The app asks servers and hands it the answer.` },
  { call: "the preferences", pattern: /\bUserDefaults\b|\bCFPreferences\w*/g, fix: `${who} is pure. The app reads and writes its preferences, and hands it the stored value.` },
  { call: "the window list", pattern: /\bCGWindowList\w*|\bCGWindowID\b|\bNSRunningApplication\b/g, fix: `${who} is pure. The app reads the window list and the running apps, and hands it records.` },
  { call: "the screen, the mouse or an event", pattern: /\bNSScreen\b|\bNSEvent\b|\bCGEvent\w*|\bNSWorkspace\b|\bNotificationCenter\b|\bNSCursor\b/g, fix: `${who} is pure. The app reads the screen, the mouse and the system's notices, and hands it values.` },
  { call: "a window", pattern: /\b(NSWindow\w*|NSPanel|NSApp|NSApplication|NSView)\b/g, fix: `${who} is pure. The panel is the app's, in a folder of its own.` },
];

export const deck = [
  {
    folder: "app/deck/",
    imports: ["AppKit", "Foundation", "WebKit"],
    importFix: "The Deck's host draws the page in deck/ in a WKWebView, and hands the app a view and a picture. Kit's values come to it as any Encodable, so it needs nothing of the app's.",
    calls: [
      { call: "URLSession", pattern: /\bURLSession\w*/g, fix: "The host serves the page's own files through the scheme deck:, and asks no server." },
      { call: "Process", pattern: /\bProcess\b|\bposix_spawn\w*/g, fix: "The host draws a page, and runs no program." },
      { call: "a script message handler", pattern: /\bWKScriptMessageHandler\w*|\baddScriptMessageHandler\w*|\.add\s*\([^)]*\bname\s*:/g, fix: "The page has no door back into the app. The host asks it scripts and reads their answers." },
      { call: "evaluateJavaScript", pattern: /\bevaluateJavaScript\b/g, fix: "Run the script through callAsyncJavaScript in evaluate(), which hands the arguments as values and never splices them into source." },
      { call: "a load that is not deck:", pattern: /\bloadFileURL\b|\bloadHTMLString\b|\bloadSimulatedRequest\w*|\bmimeType\s*:/g, fix: "The page loads only through the scheme deck:, from the folder the host is handed, so every file carries the policy header." },
      { call: "a window", pattern: /\b(NSWindow\w*|NSPanel|NSApp|NSApplication)\b/g, fix: "The host draws into a view that no window holds. The window that puts it on screen is the app's, outside app/deck/." },
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "The host serves the folder it is handed." },
    ],
  },
  {
    folder: "app/deck/tests/",
    imports: ["AppKit", "CoreGraphics", "DeckHost", "Foundation", "Testing"],
    importFix: "The host's tests run it on their own page, read its pictures through AppKit and the window list through CoreGraphics, and need nothing else.",
    calls: [
      { call: "URLSession", pattern: /\bURLSession\w*/g, fix: "A test of the host reaches no server. The page's own request to one is the thing it tests." },
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "A test of the host works in its own page's folder or a temporary one, never in the home folder." },
    ],
  },
  {
    folder: "app/deck/proof/",
    imports: ["AppKit", "CoreGraphics", "DeckHost", "Foundation", "Kit"],
    importFix: "The proof plays a recording through Kit into the page, in the host, and asks the page its questions. It is not the app's, so it needs nothing of the app's.",
    calls: [{ call: "URLSession", pattern: /\bURLSession\w*/g, fix: "The proof reads a recording from the source tree and reaches no server." }],
  },
  {
    folder: "app/deck/proof/tests/",
    imports: ["DeckHost", "DeckProof", "Foundation", "Kit", "Testing"],
    importFix: "The kept flow draws the recordings through the proof and holds its answers to the budget beside it.",
    calls: [{ call: "URLSession", pattern: /\bURLSession\w*/g, fix: "The kept flow reaches no server. The page's own requests are what it holds to none." }],
  },
  {
    folder: "app/deck/window/",
    imports: ["CoreGraphics", "Foundation", "ITerm2"],
    importFix: "The window's rules are pure: they take what the app reads of the Mac as values, and say what the panel does. The panel, which imports AppKit, is in a folder of its own below this one.",
    calls: rules("The Deck window's rules"),
  },
  {
    folder: "app/deck/window/tests/",
    imports: ["CoreGraphics", "DeckWindow", "Foundation", "ITerm2", "Testing"],
    importFix: "The window's rules are tested on values written by hand, on a clock the test gives them, and nothing else.",
    calls: rules("A test of the Deck window's rules"),
  },
  {
    folder: "app/outside/iterm2/",
    imports: ["CoreGraphics", "Foundation"],
    importFix: "iTerm2's rules read records of the window list that the app hands them, and need Foundation and the geometry of CoreGraphics.",
    calls: rules("iTerm2's rules"),
  },
  {
    folder: "app/outside/iterm2/tests/",
    imports: ["CoreGraphics", "Foundation", "ITerm2", "Testing"],
    importFix: "iTerm2's rules are tested on lists written by hand, and nothing else.",
    calls: rules("A test of iTerm2's rules"),
  },
];
