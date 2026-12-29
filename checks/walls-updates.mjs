// The walls of the updater: its rules, which are pure, Sparkle as the app runs it, and the rules' tests. walls.mjs
// takes these rows beside its own, and sparkle.test.mjs holds that no other file imports Sparkle.

// What pure code may not call: it takes the world as values.
const pure = (who) => [
  { call: "Date()", pattern: /\bDate\s*\(\s*\)|\bDate\.now\b/g, fix: `${who} is pure. Take now as a parameter.` },
  { call: "Process", pattern: /\bProcess\b/g, fix: `${who} is pure. The app runs programs and hands it the result.` },
  { call: "FileManager", pattern: /\bFileManager\b/g, fix: `${who} is pure. The app reads files and hands it the values.` },
  { call: "URLSession", pattern: /\bURLSession\w*/g, fix: `${who} is pure. The app asks servers and hands it the answer.` },
];

export const updates = [
  {
    folder: "app/updates/",
    imports: ["Foundation", "Kit"],
    importFix: "The updater's rules are pure: when an install happens, from what the person is doing, and whether this copy updates itself, from what the updater holds. Sparkle and AppKit are in app/updates/sparkle/, which hands the rules plain values.",
    calls: pure("A rule of the updater"),
  },
  {
    folder: "app/updates/sparkle/",
    imports: ["AppKit", "Foundation", "Kit", "Observation", "Sparkle"],
    importFix: "The updater is Sparkle as the app runs it: Sparkle, the app's activation from AppKit, and Kit's Updating. What it shows is Settings', which reads it.",
    calls: [
      { call: "Process", pattern: /\bProcess\b|\bposix_spawn\w*/g, fix: "The updater runs no program. Sparkle's own installer quits the app, swaps the bundle and starts the new one." },
      { call: "URLSession", pattern: /\bURLSession\w*/g, fix: "The updater sends no request of its own. Sparkle reads the feed named in Info.plist." },
    ],
  },
  {
    folder: "app/updates/tests/",
    imports: ["Foundation", "Kit", "QotaFolioKit", "Testing"],
    importFix: "The rules' tests hand them moments and looks written by hand, and need nothing else: no Sparkle and no AppKit.",
    calls: [],
  },
];
