// The walls of what installs the plugin and removes the product: Connect Claude Code, the app's hold on it, and
// Uninstall's table of places. walls.mjs takes these rows beside its own.
export const install = [
  {
    folder: "app/outside/claude-code/",
    imports: ["Darwin", "Foundation", "Kit"],
    importFix: "Connect Claude Code is one link in the home folder it is handed, to the bundle it is handed, and answers in Kit's Connection. It needs nothing else.",
    calls: [
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "The link takes its home folder. The launch names it: the release's own, or a scratch folder." },
      { call: "Bundle.main", pattern: /\bBundle\.main\b/g, fix: "The link takes the app it points at. The launch hands it the running one." },
      { call: "Process", pattern: /\bProcess\b|\bposix_spawn\w*/g, fix: "The app never runs claude. Connect is one link, made with a file system call." },
    ],
  },
  {
    folder: "app/outside/claude-code/tests/",
    imports: ["ClaudeCode", "Foundation", "Kit", "Testing"],
    importFix: "The link's tests make it on a home folder of their own, and need nothing else.",
    calls: [
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "A test of the link works in a temporary folder, never in the home folder." },
    ],
  },
  {
    folder: "app/settings/claude-code/",
    imports: ["ClaudeCode", "Foundation", "Kit", "Observation"],
    importFix: "The app's hold on Connect is the link's state and its press, for the views to read. The link's rules are in app/outside/claude-code/.",
    calls: [
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "The hold takes its home folder. The launch names it: the release's own, or a scratch folder." },
      { call: "Bundle.main", pattern: /\bBundle\.main\b/g, fix: "The hold takes the app it points at. The launch hands it the running one." },
      { call: "a knob of the stage", pattern: /QOTAFOLIO_\w+|ProcessInfo/g, fix: "The hold knows no stage. The launch hands it the scratch home a lane names." },
    ],
  },
  {
    folder: "app/uninstall/",
    imports: ["ClaudeCode", "Foundation", "Kit"],
    importFix: "Uninstall's table names places in the home folders it is handed, from the identity it is handed, which is Kit's AppIdentity, and removes them. The preferences, the Accessibility entry and the Trash reach it as calls its caller hands.",
    calls: [
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "The table takes its home folders. Uninstall QotaFolio… hands it the real one." },
      { call: "Bundle.main", pattern: /\bBundle\.main\b/g, fix: "The table takes the app it moves to the Trash. Uninstall QotaFolio… hands it the running one." },
      { call: "AppIdentity.current", pattern: /\bAppIdentity\.current\b/g, fix: "The table takes the identity. Uninstall QotaFolio… hands it the running one." },
      { call: "the system's services", pattern: /\bProcess\b|\bUserDefaults\b|\btrashItem\b|\bNSWorkspace\b/g, fix: "The table is handed removeDomain, resetAccess and trash, so a test never reaches the person's settings or his Trash." },
    ],
  },
  {
    folder: "app/uninstall/tests/",
    imports: ["ClaudeCode", "Foundation", "Kit", "QotaFolioKit", "Testing"],
    importFix: "Uninstall's tests run the table on a home folder of their own, with stand-ins for the system's calls, and need nothing else.",
    calls: [
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "A test of Uninstall works in a temporary folder, never in the home folder." },
      { call: "AppIdentity.current", pattern: /\bAppIdentity\.current\b/g, fix: "A test names the identity it removes, never the running one." },
      { call: "the system's services", pattern: /\bProcess\b|\bUserDefaults\b|\btrashItem\b/g, fix: "A test hands the table stand-ins for the preferences, the Accessibility entry and the Trash." },
    ],
  },
];
