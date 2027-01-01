// The wall of the board's host: the part of `qota` that runs the JavaScript of board/ and hands it what it may reach of the Mac.
// The rules of the walls are in walls.mjs.
export const board = [
  {
    folder: "app/board/",
    imports: ["Darwin", "Foundation", "JavaScriptCore"],
    importFix: "The board's host runs the board and answers its functions with plain values. What the store says is handed to it.",
    calls: [
      { call: "URLSession", pattern: /\bURLSession\w*/g, fix: "The board asks no server. What it reads is on this Mac." },
      { call: "/usr/bin/git", pattern: /\bxcrun\b|\bxcode-select\b/g, fix: "On a Mac without Apple's tools it opens a window that offers them. BoardGit finds the git behind it as a file." },
      { call: "a window", pattern: /\b(NSWindow\w*|NSPanel|NSApp|NSApplication|NSWorkspace|NSAlert)\b/g, fix: "qota shows nothing on screen. The board prints its page." },
      { call: "the preferences", pattern: /\bUserDefaults\b|\bCFPreferences\w*/g, fix: "The board keeps no setting. Its pages lie in the Mac's temporary folder between two calls." },
      { call: "the Keychain", pattern: /\bSecItem\w+|\bSecKeychain\w*|\bkSec\w+/g, fix: "The board reads files of a work, and no sign-in." },
      { call: "a loaded library", pattern: /\bdlopen\b|\bNSClassFromString\b/g, fix: "The board's host is this folder and the engine of macOS." },
    ],
  },
];
