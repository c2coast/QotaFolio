// The walls of the Deck's folders: its host, which draws the page, its proof, its window's rules, its panel and its
// holder, and the rules of iTerm2's windows that these read, each with its tests. walls.mjs puts them among the other
// walls.
import { present } from "./pure.mjs";

// What the window's rules and iTerm2's rules may not reach: they are pure. They take the time, the screen, the
// window list and the mouse as values the app reads. A window, a panel, a screen and an event are the app's. The rules of
// a sign-in's place, in walls-signin.mjs, are held to the same.
export const rules = (who) => [
  { call: "a clock", pattern: new RegExp(`${present.source}|${/\b(Continuous|Suspending)Clock\b|\bDispatchTime\b|\bCACurrentMediaTime\b|\bmach_\w*time\w*|\bsystemUptime\b|\bTimer\b/.source}`, "g"), fix: `${who} is pure. It takes the time as a Duration from the caller.` },
  { call: "Process", pattern: /\bProcess\b|\bposix_spawn\w*/g, fix: `${who} is pure. The app runs programs and hands it the result.` },
  { call: "FileManager", pattern: /\bFileManager\b/g, fix: `${who} is pure. The app reads files and hands it the values.` },
  { call: "URLSession", pattern: /\bURLSession\w*/g, fix: `${who} is pure. The app asks servers and hands it the answer.` },
  { call: "the preferences", pattern: /\bUserDefaults\b|\bCFPreferences\w*/g, fix: `${who} is pure. The app reads and writes its preferences, and hands it the stored value.` },
  { call: "the window list", pattern: /\bCGWindowList\w*|\bCGWindowID\b|\bNSRunningApplication\b/g, fix: `${who} is pure. The app reads the window list and the running apps, and hands it records.` },
  { call: "the screen, the mouse or an event", pattern: /\bNSScreen\b|\bNSEvent\b|\bCGEvent\w*|\bNSWorkspace\b|\bNotificationCenter\b|\bNSCursor\b/g, fix: `${who} is pure. The app reads the screen, the mouse and the system's notices, and hands it values.` },
  { call: "a window", pattern: /\b(NSWindow\w*|NSPanel|NSApp|NSApplication|NSView)\b/g, fix: `${who} is pure. The panel is the app's, in a folder of its own.` },
];

// What the panel may not do: it never takes the keyboard, never activates the app, never comes forward by itself,
// needs no permission and reads no window's name, gives the page no door back, and reaches nothing beyond the Mac it
// sits on. Its tests also never put it on screen.
const panel = (who) => [
  { call: "a way to the front", pattern: /\borderFront\w*|\bmakeKey\w*|\bmakeMain\w*|\bactivate\s*\(|\bsetActivationPolicy\b|\bbecomeKey\w*/g, fix: `${who} never takes the keyboard and never comes forward by itself. Order it relative to the iTerm2 window, through the Mac's order.` },
  { call: "a window's name or a permission", pattern: /\bkCGWindowName\b|\bkCGWindowOwnerName\b|\bCGPreflight\w*|\bCGRequest\w*|\bAXIsProcessTrusted\w*|\bAXUIElement\w*/g, fix: `${who} reads the window list's numbers, owners, layers and bounds, which need no permission. A name needs Screen Recording.` },
  { call: "a script message handler", pattern: /\bWKScriptMessageHandler\w*|\baddScriptMessageHandler\w*/g, fix: `The page has no door back into the app. ${who} pushes cards through the host and reads what show answers.` },
  { call: "URLSession", pattern: /\bURLSession\w*/g, fix: `${who} draws the page and asks no server.` },
  { call: "Process", pattern: /\bProcess\b|\bposix_spawn\w*/g, fix: `${who} runs no program.` },
  { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: `${who} reads the page's folder and the preferences store its holder hands it.` },
];

// What the reader of panes may not do: it reads iTerm2's accessibility tree and never acts on it. The one setter it
// needs is the messaging timeout of an element, which keeps a busy iTerm2 from stalling it.
const reader = (who) => [
  ...rules(who).filter(({ call }) => call !== "the window list"),
  { call: "a setter of Accessibility", pattern: /\bAXUIElementSet(?!MessagingTimeout\b)\w*|\bAXReplaceRangeWithText\b|\bkAXReplaceRange\w*/g, fix: `${who} reads and never sets. No attribute of iTerm2 is written.` },
  { call: "an action of Accessibility", pattern: /\bAXUIElementPerformAction\b|\bAXUIElementPostKeyboardEvent\b|\bkAX\w*Action\b/g, fix: `${who} reads and never acts. No action is performed on iTerm2 and no key is posted.` },
  { call: "a watch of Accessibility", pattern: /\bAXObserver\w*/g, fix: `${who} is asked at a look and keeps no watch. The holder's follower says when to look.` },
  { call: "a running app", pattern: /\bNSRunningApplication\b/g, fix: `${who} is handed iTerm2's process id. The app finds the process.` },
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
    imports: ["CoreGraphics", "Foundation", "ITerm2", "Kit"],
    importFix: "The window's rules are pure: they take what the app reads of the Mac as values, and Kit's decks and focus, and say what the panel does. The panel, which imports AppKit, is in a folder of its own below this one.",
    calls: rules("The Deck window's rules"),
  },
  {
    folder: "app/deck/window/tests/",
    imports: ["CoreGraphics", "DeckWindow", "Foundation", "ITerm2", "Kit", "Testing"],
    importFix: "The window's rules are tested on values written by hand, Kit's decks among them, on a clock the test gives them, and nothing else.",
    calls: rules("A test of the Deck window's rules"),
  },
  {
    folder: "app/deck/window/panel/",
    imports: ["AppKit", "CoreGraphics", "DeckHost", "DeckWindow", "Foundation", "ITerm2", "Kit", "QuartzCore"],
    importFix: "The panel puts the host's page on screen over an iTerm2 window and feeds the window's rules what it reads of the Mac. Kit gives it the glass's design values; it takes the cards as any Encodable, so it needs nothing of the hub.",
    calls: panel("The Deck's panel"),
  },
  {
    folder: "app/deck/window/panel/tests/",
    imports: ["AppKit", "CoreGraphics", "DeckHost", "DeckPanel", "DeckProof", "DeckWindow", "Foundation", "ITerm2", "Kit", "Testing"],
    importFix: "The panel's tests make a panel and never order it in, give it a Mac written by hand, and show it the recordings' cards through the proof.",
    calls: [
      ...panel("A test of the Deck's panel"),
      { call: "an order on screen", pattern: /\.order\s*\(|\borderOut\b|\borderBack\b|\bisVisible\b/g, fix: "A test never orders the panel in or out. Give the Deck a Mac whose order records what it was told." },
    ],
  },
  {
    folder: "app/deck/holder/",
    imports: ["AppKit", "DeckPanel", "DeckWindow", "Foundation", "ITerm2", "Kit", "OSLog", "Panes"],
    importFix: "The holder reads the hub's decks and the switch as streams it is handed, the binding's rules from DeckWindow, the Mac's front app and window list, and iTerm2's panes through the reader of panes, and keeps the panel's Decks. It needs nothing of the hub, the settings or the stage.",
    calls: [
      ...panel("The holder of the Decks"),
      { call: "a knob of the stage", pattern: /QOTAFOLIO_\w+|ProcessInfo/g, fix: "The holder knows no stage. A lane's launch hands the report its file." },
      { call: "UserDefaults.standard", pattern: /\.standard\b/g, fix: "The holder keeps each Deck's place in the preferences it is handed. The app hands it UserDefaults.standard." },
    ],
  },
  {
    folder: "app/deck/holder/tests/",
    imports: ["DeckWindow", "Foundation", "ITerm2", "Kit", "QotaFolioKit", "Testing"],
    importFix: "The holder's tests give it a Mac written by hand and stand-in Decks, and need nothing else.",
    calls: [
      ...panel("A test of the holder"),
      { call: "a real Deck", pattern: /\bWindowDeck\b|\bWindowReader\b|\bNSWorkspace\b/g, fix: "A test of the holder never makes a real Deck or reads the Mac. Hand it a Mac of its own and stand-in Decks." },
    ],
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
  {
    folder: "app/outside/iterm2/panes/",
    imports: ["ApplicationServices", "CoreGraphics", "Foundation", "ITerm2", "Security"],
    importFix: "The reader of panes reads iTerm2's accessibility tree through ApplicationServices, in the geometry of CoreGraphics, and answers in ITerm2's values. It reads its own signature through Security, so a build under the release's identifier that is not the signed release never asks. It finds no process and shows nothing, so it needs no AppKit.",
    calls: reader("The reader of panes"),
  },
  {
    folder: "app/outside/iterm2/panes/tests/",
    imports: ["CoreGraphics", "Foundation", "ITerm2", "Panes", "Security", "Testing"],
    importFix: "The reader's tests hold its pure parts: the names of System Settings' pane, the rows told from a text written by hand, and which program may ask, with the test's own signature.",
    calls: [
      ...rules("A test of the reader of panes"),
      { call: "Accessibility", pattern: /\bAXUIElement\w*|\bAXIsProcessTrusted\w*|\bLivePanes\b|\bPaneAccess\b/g, fix: "A test process has no permission. The live reads are proven by tools/panes." },
    ],
  },
  {
    folder: "app/main/DeckPage.swift",
    imports: ["Foundation"],
    importFix: "It finds the page's folder in the app's bundle, and needs Foundation alone.",
    calls: [],
  },
];
