// The walls of the Health list's folders: its lines, which are pure, the app's side that reads the facts, and their
// tests. The rules of the walls are in walls.mjs.

// What pure code may not call: it takes the world as values.
const pure = (who) => [
  { call: "Date()", pattern: /\bDate\s*\(\s*\)|\bDate\.now\b/g, fix: `${who} is pure. Take now as a parameter.` },
  { call: "Process", pattern: /\bProcess\b/g, fix: `${who} is pure. The app runs programs and hands it the result.` },
  { call: "FileManager", pattern: /\bFileManager\b/g, fix: `${who} is pure. The app reads files and hands it the values.` },
  { call: "URLSession", pattern: /\bURLSession\w*/g, fix: `${who} is pure. The app asks servers and hands it the answer.` },
];

export const health = [
  {
    folder: "app/health/",
    imports: ["Foundation", "Kit"],
    importFix: "A line of the Health list is a pure function from the fact it reads to Kit's HealthLine. The app's side, in app/health/host/, reads the fact and hands the line a plain value.",
    calls: [
      ...pure("A line of the Health list"),
      { call: "a permission", pattern: /\bAXIsProcessTrusted\w*|\bPaneAccess\b|\bSMAppService\b/g, fix: "A line takes the permission and the login item as values. The app's side reads them, because macOS judges them for the app's own process." },
      { call: "the preferences", pattern: /\bUserDefaults\b|\bCFPreferences\w*|\bDeckSwitch\b/g, fix: "A line takes the Deck's switch as a value. The app's side reads it." },
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "A line takes the connection as a value, which the connection's own folder reads." },
    ],
  },
  {
    folder: "app/health/tests/",
    imports: ["Foundation", "Health", "Kit", "Testing"],
    importFix: "The lines' tests hand each line a fact and read the sentence. They need nothing else.",
    calls: [
      { call: "a permission", pattern: /\bAXIsProcessTrusted\w*|\bPaneAccess\b|\bSMAppService\b/g, fix: "A test of a line hands it the permission as a value, and never reads the Mac's." },
    ],
  },
  {
    folder: "app/health/host/",
    imports: ["Foundation", "Health", "Kit", "Panes", "QotaFolioModel"],
    importFix: "The app's side of the Health list reads each fact where the app keeps it, and hands the pure lines plain values. The lines are in app/health/.",
    calls: [
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "The host is handed the connection, the login item and the accounts as functions. The app wires the real ones." },
      { call: "Process", pattern: /\bProcess\b|\bposix_spawn\w*/g, fix: "The host runs no program." },
      { call: "URLSession", pattern: /\bURLSession\w*/g, fix: "The host sends no request: it reads what the app already holds." },
      { call: "FileManager", pattern: /\bFileManager\b/g, fix: "The host reads no file. The connection's own folder reads the link and hands the host the answer." },
    ],
  },
  {
    folder: "app/health/host/tests/",
    imports: ["Foundation", "Health", "Hub", "Kit", "QotaFolioKit", "QotaFolioModel", "Store", "Testing"],
    importFix: "The host's tests hand it closures in place of the Mac, ask it through the hub on a socket in a temporary folder, and run a refused sign-in from the vault through the catalog on a store there.",
    calls: [
      { call: "a permission", pattern: /\bAXIsProcessTrusted\w*|\bPaneAccess\b|\bSMAppService\b/g, fix: "A test hands the host the permission as a closure, and never reads the Mac's." },
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "A test of the host works in a temporary folder, never in the home folder." },
    ],
  },
];
