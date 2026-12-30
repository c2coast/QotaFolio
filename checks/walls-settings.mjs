// The walls of app/settings/, a folder for each thing the app keeps in its preferences: version 1.0.0's settings carried
// once, the accounts a person hid, the Deck's switch, and how tall the panel's cards are. Connect's, which keeps none,
// is in walls-install.mjs. The rules of the walls are in walls.mjs.

// What pure code may not call: it takes the world as values.
const pure = (who) => [
  { call: "Date()", pattern: /\bDate\s*\(\s*\)|\bDate\.now\b/g, fix: `${who} is pure. Take now as a parameter.` },
  { call: "Process", pattern: /\bProcess\b/g, fix: `${who} is pure. The app runs programs and hands it the result.` },
  { call: "FileManager", pattern: /\bFileManager\b/g, fix: `${who} is pure. The app reads files and hands it the values.` },
  { call: "URLSession", pattern: /\bURLSession\w*/g, fix: `${who} is pure. The app asks servers and hands it the answer.` },
];

export const settings = [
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
    imports: ["Foundation", "QotaFolioKit", "Testing"],
    importFix: "The carry's tests write a file in a temporary folder and read the domain back, and need nothing else.",
    calls: [
      { call: "UserDefaults", pattern: /\bUserDefaults\b/g, fix: "A test of the carry never opens a real defaults domain. Run the carry on dictionaries." },
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "A test of the carry works in a temporary folder, never in the home folder." },
    ],
  },
  {
    folder: "app/settings/hidden/",
    imports: ["Foundation", "QotaFolioModel"],
    importFix: "The hidden accounts are a key, a list of ids and a filter, which the app's framework and qota both compile. They need Foundation and QotaFolioModel alone.",
    calls: [
      ...pure("The list of hidden accounts"),
      { call: "a defaults domain", pattern: /\bUserDefaults\s*\(|\bUserDefaults\.standard\b|\.standard\b/g, fix: "The list reads and writes the defaults it is handed. The app hands it its own, and qota opens the app's domain by name." },
    ],
  },
  {
    folder: "app/settings/hidden/tests/",
    imports: ["Foundation", "QotaFolioKit", "QotaFolioModel", "Testing"],
    importFix: "The tests of the hidden accounts run the list and the filter on values, and need nothing else.",
    calls: [
      { call: "UserDefaults", pattern: /\bUserDefaults\b/g, fix: "A test of the hidden accounts never opens a real defaults domain. Run the list and the filter on values." },
    ],
  },
  {
    folder: "app/settings/deck/",
    imports: ["Foundation", "Kit", "Observation"],
    importFix: "The Deck's switch is Kit's choices in the defaults it is handed, with a stream of their changes. The kernel's word on a process, a knob of the stage, a window or a view belongs to the app, which hands it what it needs.",
    calls: [
      { call: "UserDefaults.standard", pattern: /\.standard\b/g, fix: "The switch writes the defaults it is handed. The app hands it UserDefaults.standard." },
      { call: "a knob of the stage", pattern: /QOTAFOLIO_\w+|ProcessInfo/g, fix: "The switch knows no stage. A lane's launch hands it allowedHere." },
    ],
  },
  {
    folder: "app/settings/deck/tests/",
    imports: ["Foundation", "Kit", "QotaFolioKit", "Testing"],
    importFix: "The switch's tests run it on defaults of their own and processes named by hand, and need nothing else.",
    calls: [
      { call: "UserDefaults.standard", pattern: /\.standard\b/g, fix: "A test of the switch never opens a real defaults domain. Make a suite of its own." },
    ],
  },
  {
    folder: "app/settings/cards/",
    imports: ["Foundation", "Observation"],
    importFix: "The cards' density is a value kept in the defaults it is handed. What a card looks like in each density is the panel's, in app/views/panel/.",
    calls: [
      { call: "UserDefaults.standard", pattern: /\.standard\b/g, fix: "The density is kept in the defaults it is handed. The app hands it UserDefaults.standard." },
      { call: "a knob of the stage", pattern: /QOTAFOLIO_\w+|ProcessInfo/g, fix: "The density knows no stage. The tool that draws the views sets it as a person does." },
    ],
  },
  {
    folder: "app/settings/cards/tests/",
    imports: ["Foundation", "QotaFolioKit", "Testing"],
    importFix: "The density's tests run it on defaults of their own, and need nothing else.",
    calls: [
      { call: "UserDefaults.standard", pattern: /\.standard\b/g, fix: "A test of the density never opens a real defaults domain. Make a suite of its own." },
    ],
  },
];
