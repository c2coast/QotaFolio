import { providers, signins } from "./walls-providers.mjs";

// The walls of the new tree. A Swift file obeys the wall of the deepest folder that holds it. It may import
// only the modules its wall lists, and it may not make the calls its wall names. Each refusal names its fix.

// What pure code may not call: it takes the world as values.
const pure = (who) => [
  { call: "Date()", pattern: /\bDate\s*\(\s*\)|\bDate\.now\b/g, fix: `${who} is pure. Take now as a parameter.` },
  { call: "Process", pattern: /\bProcess\b/g, fix: `${who} is pure. The app runs programs and hands it the result.` },
  { call: "FileManager", pattern: /\bFileManager\b/g, fix: `${who} is pure. The app reads files and hands it the values.` },
  { call: "URLSession", pattern: /\bURLSession\w*/g, fix: `${who} is pure. The app asks servers and hands it the answer.` },
];

export const walls = [
  {
    folder: "kit/",
    imports: ["Foundation"],
    importFix: "kit is pure. Code that needs another module belongs in the app, which hands kit plain values.",
    calls: pure("kit"),
  },
  {
    folder: "kit/tests/",
    imports: ["Foundation", "Kit", "Store", "Testing"],
    importFix: "kit's tests use Kit and Swift Testing, and read the frozen record through Store's reader of 1.0.0's history. A test of the app's code goes beside that code.",
    calls: [],
  },
  {
    folder: "providers/",
    imports: ["Foundation", "Kit"],
    importFix: "A provider turns its answer into Kit's values, with Foundation alone. The Collector sends its request, the vault keeps its sign-in, and the Recorder keeps what it reads.",
    calls: [
      { call: "URLSession", pattern: /\bURLSession\w*/g, fix: "A provider describes its request. The Collector sends it." },
      { call: "Date()", pattern: /\bDate\s*\(\s*\)|\bDate\.now\b/g, fix: "A provider is pure. Take now as a parameter: the moment the answer came." },
      { call: "the Keychain", pattern: /\bSecItem\w+|\bSecKeychain\w*|\bkSec\w+/g, fix: "Sign-ins live in the vault. The Collector attaches the token to the request." },
      { call: "the preferences", pattern: /\bUserDefaults\b|\bCFPreferences\w*/g, fix: "A provider reads no setting. What it needs comes in its answer." },
      { call: "the store", pattern: /\bRecorder\b|\bsqlite3?_\w+|\bDatabase(Pool|Queue)\b/g, fix: "A provider returns a reading. The Recorder stores it." },
      { call: "FileManager", pattern: /\bFileManager\b/g, fix: "A provider reads the answer it is handed, and no file." },
      { call: "Process", pattern: /\bProcess\b/g, fix: "A provider reads the answer it is handed, and runs no program." },
    ],
  },
  ...signins,
  {
    folder: "app/signin/",
    imports: ["Foundation", "QotaFolioCore"],
    importFix: "What every sign-in flow is handed is a contract: the browser, the clock, the random bytes and the question of whose account a grant is. What reaches the Mac is in app/signin/system/.",
    calls: pure("What a sign-in flow is handed"),
  },
  {
    folder: "app/signin/system/",
    imports: ["AppKit", "Foundation", "QotaFolioCore"],
    importFix: "The sign-in flows' edges reach the Mac's browser, clock and random bytes, and hand the flows plain values. They need nothing else.",
    calls: [],
  },
  {
    folder: "app/providers/",
    imports: ["Foundation", "Kit", ...providers],
    importFix: "What the app keeps of the providers is Kit's values and each provider's own module: the parts each provider folder holds, and what one reading says otherwise than another.",
    calls: pure("What the app keeps of the providers"),
  },
  {
    folder: "app/providers/tests/",
    imports: ["Foundation", "Kit", ...providers, "QotaFolioCore", "Testing"],
    importFix: "The fixture test reads each provider's fixtures, runs the status through the poll's own rule from QotaFolioCore, and the body through the provider's module. It needs nothing else.",
    calls: [
      { call: "URLSession", pattern: /\bURLSession\w*/g, fix: "A fixture is the answer, recorded. The test sends no request." },
    ],
  },
  {
    folder: "app/views/panel/",
    imports: ["Foundation", "Graph", "Kit", "QotaFolioCore", "SwiftUI"],
    importFix: "The panel's views lay out Kit's value in the design values, and say the card's words from the account and its face, which the old tree's card hands them with the value and the words.",
    calls: pure("The panel's views"),
  },
  {
    folder: "app/views/menubar/",
    imports: ["AppKit", "CoreGraphics", "Kit"],
    importFix: "The menu bar's strip draws Kit's value in the design values. The old tree's controller hands it each account and the words of one with no reading.",
    calls: pure("The menu bar's strip"),
  },
  {
    folder: "app/views/menubar/tests/",
    imports: ["Foundation", "Kit", "Testing"],
    importFix: "The strip's tests run it on made-up readings, and need nothing else.",
    calls: [],
  },
  {
    folder: "app/views/panel/graph/",
    imports: ["Foundation", "Kit", "SwiftUI"],
    importFix: "The graph draws a week picture it is handed. What it needs from the Mac comes in as plain values.",
    calls: pure("The graph"),
  },
  {
    folder: "app/views/panel/graph/tests/",
    imports: ["Accessibility", "Foundation", "Graph", "Kit", "SwiftUI", "Testing"],
    importFix: "The graph's tests read its geometry, what it says aloud and the image it draws. Nothing else.",
    calls: [],
  },
  {
    folder: "app/lease/",
    imports: ["Darwin", "Dispatch", "Foundation"],
    importFix: "The lease is a lock on a file it is handed. The app derives the file from its identity and passes it in.",
    calls: [
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "The lease takes its file. The app finds the home folder." },
    ],
  },
  {
    folder: "app/lease/tests/",
    imports: ["Darwin", "Foundation", "Testing"],
    importFix: "The lease's tests take a real lock in a temporary folder, and need nothing else.",
    calls: [
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "A test of the lease works in a temporary folder, never in the home folder." },
    ],
  },
  {
    folder: "app/hub/",
    imports: ["Darwin", "Dispatch", "Foundation", "Kit"],
    importFix: "The hub is transport: it frames HTTP on a socket it is handed, learns the caller's process from the kernel, and hands Kit's Room plain values. The Room's rules and its text are Kit's.",
    calls: [
      { call: "URLSession", pattern: /\bURLSession\w*/g, fix: "The hub answers a socket on this Mac, and asks no server." },
      { call: "Process", pattern: /\bProcess\b|\bposix_spawn\w*/g, fix: "The hub runs no program. A post never makes the app run one." },
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "The hub takes its socket's path. The app derives it from its identity." },
      { call: "the store", pattern: /\bRecorder\b|\bsqlite3?_\w+|\bDatabase(Pool|Queue)\b|\bFileManager\b/g, fix: "The Room is kept in memory. Nothing an agent says is written." },
    ],
  },
  {
    folder: "app/hub/host/",
    imports: ["Foundation", "Hub", "Kit", "OSLog"],
    importFix: "The app's hold on the hub starts it, stops it, logs a start that failed, and hands the host Kit's session week of each post. The hub's work is in app/hub/.",
    calls: [
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "The app hands the hub's socket, which its identity derives." },
    ],
  },
  {
    folder: "app/hub/tests/",
    imports: ["Darwin", "Foundation", "Hub", "Kit", "Testing"],
    importFix: "The hub's tests run it on a socket in a temporary folder and ask it as qota does, and need nothing else.",
    calls: [
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "A test of the hub works in a temporary folder, never in the home folder." },
    ],
  },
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
    folder: "app/link/",
    imports: ["Darwin", "Foundation", "QotaFolioModel"],
    importFix: "The link is one path in the home folder it is handed, pointed at the bundle it is handed, and needs nothing else.",
    calls: [
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "The link takes its home folder. The launch hands it the real one." },
      { call: "Bundle.main", pattern: /\bBundle\.main\b/g, fix: "The link takes the bundle it points at. The launch hands it the running one." },
      { call: "AppIdentity.current", pattern: /\bAppIdentity\.current\b/g, fix: "The link takes the identity. The launch hands it the running one." },
    ],
  },
  {
    folder: "app/link/tests/",
    imports: ["Foundation", "QotaFolioModel", "Testing"],
    importFix: "The link's tests keep it on a home folder of their own, and need nothing else.",
    calls: [
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "A test of the link works in a temporary folder, never in the home folder." },
      { call: "AppIdentity.current", pattern: /\bAppIdentity\.current\b/g, fix: "A test names the identity it keeps the link for, never the running one." },
    ],
  },
  {
    folder: "app/main/tests/",
    imports: ["Foundation", "QotaFolioModel", "Testing"],
    importFix: "The tests of the app's identity read its names through QotaFolioModel, and need nothing else.",
    calls: [
      { call: "AppIdentity.current", pattern: /\bAppIdentity\.current\b/g, fix: "A test names the identity it reads, the release's or a development build's, never the running one." },
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "A test hands the identity a home folder of its own, never the real one." },
    ],
  },
  {
    folder: "app/settings/legacy/",
    imports: ["Foundation"],
    importFix: "The carry reads one file and writes one domain it is handed, with Foundation alone.",
    calls: [
      ...pure("The carry").filter(({ call }) => call !== "FileManager"),
      { call: "UserDefaults.standard", pattern: /\bUserDefaults\.standard\b|\.standard\b/g, fix: "The carry writes the defaults it is handed. The app hands it UserDefaults.standard." },
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "The carry takes the file it reads. The app derives it from its identity." },
    ],
  },
  {
    folder: "app/settings/legacy/tests/",
    imports: ["Foundation", "Testing"],
    importFix: "The carry's tests write a file in a temporary folder and read the domain back, and need nothing else.",
    calls: [
      { call: "UserDefaults", pattern: /\bUserDefaults\b/g, fix: "A test of the carry never opens a real defaults domain. Run the carry on dictionaries." },
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "A test of the carry works in a temporary folder, never in the home folder." },
    ],
  },
  {
    folder: "app/settings/hidden/",
    imports: ["Foundation", "QotaFolioModel"],
    importFix: "The hidden accounts are a key, a list of ids and a filter, which the app and qota both compile. They need Foundation and QotaFolioModel alone.",
    calls: [
      ...pure("The list of hidden accounts"),
      { call: "a defaults domain", pattern: /\bUserDefaults\s*\(|\bUserDefaults\.standard\b|\.standard\b/g, fix: "The list reads and writes the defaults it is handed. The app hands it its own, and qota opens the app's domain by name." },
    ],
  },
  {
    folder: "app/settings/hidden/tests/",
    imports: ["Foundation", "QotaFolioModel", "Testing"],
    importFix: "The tests of the hidden accounts run the list and the filter on values, and need nothing else.",
    calls: [
      { call: "UserDefaults", pattern: /\bUserDefaults\b/g, fix: "A test of the hidden accounts never opens a real defaults domain. Run the list and the filter on values." },
    ],
  },
  {
    folder: "app/recorder/",
    imports: ["CryptoKit", "Foundation", "GRDB", "Kit"],
    importFix: "The Recorder keeps Kit's values in SQLite through GRDB, and nothing of the old tree. The old tree hands it Kit's values.",
    calls: [
      { call: "Date()", pattern: /\bDate\s*\(\s*\)|\bDate\.now\b/g, fix: "The Recorder reads no clock. Each write takes its time from the caller." },
      { call: "Process", pattern: /\bProcess\b/g, fix: "The Recorder keeps what it is handed, and runs no program." },
      { call: "URLSession", pattern: /\bURLSession\w*/g, fix: "The Recorder keeps the answers the app was sent, and asks no server." },
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "The Recorder takes its file and the folders it reads. The app derives them from its identity." },
    ],
  },
  {
    folder: "app/recorder/tests/",
    imports: ["Foundation", "GRDB", "Kit", "QotaFolioModel", "Store", "Testing"],
    importFix: "The Recorder's tests write 1.0.0's files as 1.0.0 wrote them, its catalog through QotaFolioModel, a store of an earlier version as that version's migrations left it, through GRDB, and read the store through the Recorder.",
    calls: [
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "A test of the Recorder works in a temporary folder, never in the home folder." },
    ],
  },
  {
    folder: "app/recorder/legacy/",
    imports: ["Foundation", "Kit"],
    importFix: "The reader of 1.0.0's history turns the file's bytes into kit's values, and needs nothing else.",
    calls: pure("The reader of 1.0.0's history"),
  },
  {
    folder: "app/accounts/",
    imports: ["Foundation", "Kit", "Observation", "QotaFolioCore", "QotaFolioModel", "Store"],
    importFix: "The accounts keep the old tree's list in the Recorder's store, and read Kit's accounts back. They need nothing else.",
    calls: pure("The accounts' code"),
  },
  {
    folder: "app/accounts/tests/",
    imports: ["Darwin", "Foundation", "Kit", "OSLog", "QotaFolioCore", "QotaFolioModel", "Store", "Synchronization", "Testing"],
    importFix: "The accounts' tests run the catalog on a store in a temporary folder, and post a session's work to the app's hub on a socket there, joined to the Collector on servers the test scripts. They need nothing else.",
    calls: [
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "A test of the accounts works in a temporary folder, never in the home folder." },
    ],
  },
  {
    folder: "app/vault/",
    imports: ["Dispatch", "Foundation", "QotaFolioCore", "Security", "Synchronization"],
    importFix: "The vault keeps the sign-ins in the item store it is handed and refreshes them over the network it is handed. It needs nothing of the app's.",
    calls: [
      ...pure("The vault"),
      { call: "AppIdentity.current", pattern: /\bAppIdentity\.current\b/g, fix: "The vault takes its Keychain service from the runtime, which derives it from the app's identity." },
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "The vault keeps the sign-ins in the Keychain, and no file." },
    ],
  },
  {
    folder: "app/vault/tests/",
    imports: ["Foundation", "QotaFolioCore", "QotaFolioModel", "Testing"],
    importFix: "The vault's tests run it on the item store in memory, with a network and a catalog made for the test, and need nothing else.",
    calls: [
      { call: "AppIdentity.current", pattern: /\bAppIdentity\.current\b/g, fix: "A test of the vault reaches no identity's Keychain. It hands the vault the item store in memory." },
      { call: "Date()", pattern: /\bDate\s*\(\s*\)|\bDate\.now\b/g, fix: "A test of the vault hands it a clock that stands where the test says." },
    ],
  },
  {
    folder: "app/collector/",
    imports: ["Foundation", "Kit", "Observation", "OSLog", "QotaFolioCore", "Store", "Synchronization"],
    importFix: "The Collector polls through the clock, the network and the Mac it is handed. What touches the Mac itself lives in app/collector/system/.",
    calls: [
      { call: "Date()", pattern: /\bDate\s*\(\s*\)|\bDate\.now\b/g, fix: "The Collector reads the time from the PollClock it is handed. app/collector/system/ holds the Mac's clock." },
      { call: "URLSession", pattern: /\bURLSession\w*/g, fix: "The Collector sends through the transport it is handed. app/collector/system/ holds the URLSession transport." },
      { call: "Process", pattern: /\bProcess\b/g, fix: "The Collector asks providers over the network it is handed, and runs no program." },
      { call: "FileManager", pattern: /\bFileManager\b/g, fix: "The Collector keeps its record through the UsageRecord it is handed, and opens no file." },
      { call: "ContinuousClock", pattern: /\bContinuousClock\b/g, fix: "The Collector waits on the PollClock it is handed. app/collector/system/ holds the Mac's clock." },
      { call: "ProcessInfo", pattern: /\bProcessInfo\b/g, fix: "The Collector reads the Mac's power, heat and App Nap through what app/collector/system/ hands it." },
      { call: "NotificationCenter", pattern: /\b\w*NotificationCenter\b/g, fix: "The Collector hears the Mac's sleep, screens and clock through app/collector/system/, which observes them." },
    ],
  },
  {
    folder: "app/collector/pace/",
    imports: ["Foundation", "Kit"],
    importFix: "The pace is pure: it says when an account is next asked from the values it is handed, and the replay compiles it by path beside Kit alone. What reaches the Mac is in app/collector/system/.",
    calls: [
      ...pure("The pace"),
      { call: "ContinuousClock", pattern: /\bContinuousClock\b|\bSuspendingClock\b/g, fix: "The pace is pure. Take now as a parameter." },
    ],
  },
  {
    folder: "app/collector/system/",
    imports: ["AppKit", "CoreGraphics", "Foundation", "Network", "QotaFolioCore", "Synchronization"],
    importFix: "The Collector's edges reach the Mac's clock, network, power and screens, and hand the rest of the Collector plain values. They need nothing else.",
    calls: [],
  },
  {
    folder: "app/collector/tests/",
    imports: ["Foundation", "Kit", "OSLog", "QotaFolioCore", "QotaFolioModel", "Store", "Synchronization", "Testing"],
    importFix: "The Collector's tests run the engine and the store on a clock, a transport, a vault and a Mac made for the test, and record into a store in a temporary folder through the Collector's own record, which logs. They need nothing else.",
    calls: [
      { call: "Date()", pattern: /\bDate\s*\(\s*\)|\bDate\.now\b/g, fix: "A test of the Collector hands it a clock that stands where the test says." },
      { call: "URLSession", pattern: /\bURLSession\w*/g, fix: "A test of the Collector hands it a transport that answers as the test says, and reaches no server." },
      { call: "ContinuousPollClock", pattern: /\bContinuousPollClock\b/g, fix: "A test of the Collector hands it a clock that stands where the test says." },
      { call: "AppIdentity.current", pattern: /\bAppIdentity\.current\b/g, fix: "A test of the Collector reaches no identity's files or sign-ins." },
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "A test of the Collector works in a temporary folder, never in the home folder." },
    ],
  },
  {
    folder: "app/clock/",
    imports: ["Foundation"],
    importFix: "The app's clock is the Mac's clock and an offset, and needs Foundation alone.",
    calls: pure("The app's clock").filter(({ call }) => call !== "Date()"),
  },
  {
    folder: "app/stage/",
    imports: ["CryptoKit", "Foundation", "Kit", "QotaFolioCore", "Store", "Synchronization"],
    importFix: "The stage reads a recording and plays it to the real wiring. What it stands in for of the Mac lives in app/stage/mac/.",
    calls: [
      { call: "URLSession", pattern: /\bURLSession\w*/g, fix: "The stage answers from the recording, and nothing it holds reaches the network." },
      { call: "KeychainTokenStore", pattern: /\bKeychainTokenStore\b/g, fix: "The stage keeps the sign-ins in InMemoryItemStore, and never reaches the login Keychain." },
      { call: "AppIdentity.current", pattern: /\bAppIdentity\.current\b/g, fix: "The stage takes the store it seeds from the runtime, which derives it from the lane's identity." },
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "The stage takes the store it seeds from the runtime, which derives it from the lane's identity." },
      { call: "Process", pattern: /\bProcess\b/g, fix: "The stage plays a recording, and runs no program." },
    ],
  },
  {
    folder: "app/stage/mac/",
    imports: ["Foundation", "Observation", "QotaFolioCore", "SwiftUI"],
    importFix: "The stage's stand-ins say what they were asked, and reach nothing of the Mac's.",
    calls: [
      { call: "the Mac", pattern: /\b(NSWorkspace|UNUserNotificationCenter|SMAppService|SPU\w+|URLSession\w*|KeychainTokenStore|SkyLightScreenWatcherProbe)\b/g, fix: "A stand-in of the stage says what it was asked, and never asks the Mac." },
    ],
  },
  {
    folder: "app/stage/tests/",
    imports: ["Foundation", "Kit", "Observation", "OSLog", "QotaFolioCore", "QotaFolioModel", "Store", "Synchronization", "Testing"],
    importFix: "The stage's tests read recordings and play them to the launch the app runs, whose store logs and is observed, and need nothing else.",
    calls: [
      { call: "AppIdentity.current", pattern: /\bAppIdentity\.current\b/g, fix: "A test of the stage seeds a store in a temporary folder, never a lane's." },
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "A test of the stage works in a temporary folder, never in the home folder." },
      { call: "Date()", pattern: /\bDate\s*\(\s*\)|\bDate\.now\b/g, fix: "A test of the stage runs at the recording's moment, never the Mac's." },
    ],
  },
  {
    folder: "app/poll/",
    imports: ["Foundation", "Kit", "QotaFolioCore", "QotaFolioModel"],
    importFix: "The poll's mapping turns the old tree's snapshot and failure into Kit's values, and back. It needs nothing else.",
    calls: pure("The poll's mapping"),
  },
  {
    folder: "app/poll/tests/",
    imports: ["Foundation", "Kit", "QotaFolioCore", "QotaFolioModel", "Store", "Testing"],
    importFix: "The mapping's tests run it on values worked by hand and through a store in a temporary folder, and need nothing else.",
    calls: [
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "A test of the mapping works in a temporary folder, never in the home folder." },
    ],
  },
];
