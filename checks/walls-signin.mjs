import { pure } from "./pure.mjs";

// The walls of a sign-in: what every provider's flow is handed, implements and reports, what a person reads when one
// fails, and the vault that keeps what it brings. walls.mjs takes these rows beside its own. Each provider's flow has
// its wall in walls-providers.mjs.
export const signin = [
  {
    folder: "app/signin/",
    imports: ["Foundation", "Kit", "Observation", "QotaFolioModel"],
    importFix: "What every sign-in flow is handed, implements and reports is a contract: the browser, the clock and the random bytes, the flow itself, its steps and its failures. It names an account by Kit's id, and a provider by Kit's Provider. Beside them are the two readers of a provider's words that the flows share. What reaches the Mac is in app/signin/system/.",
    calls: pure("What a sign-in flow is handed"),
  },
  {
    folder: "app/signin/system/",
    imports: ["AppKit", "Foundation"],
    importFix: "The sign-in flows' edges reach the Mac's browser, clock and random bytes, and hand the flows plain values. They need nothing else.",
    calls: [],
  },
  {
    folder: "app/views/signin/",
    imports: ["Foundation"],
    importFix: "What a person reads of a failed sign-in is words and a wait, worked out from the failure and the moment. The step that shows them is the old tree's.",
    calls: pure("What a person reads of a failed sign-in"),
  },
  {
    folder: "app/vault/",
    imports: ["Dispatch", "Foundation", "Kit", "QotaFolioModel", "Security", "Synchronization"],
    importFix: "The vault keeps the sign-ins in the item store it is handed and refreshes them over the network it is handed. It takes an account's id and its provider from Kit, and its sign-in's name and revision from QotaFolioModel, and needs no other module.",
    calls: [
      ...pure("The vault"),
      { call: "AppIdentity.current", pattern: /\bAppIdentity\.current\b/g, fix: "The vault takes its Keychain service from the runtime, which derives it from the app's identity." },
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "The vault keeps the sign-ins in the Keychain, and no file." },
    ],
  },
  {
    folder: "app/vault/tests/",
    imports: ["Foundation", "Kit", "QotaFolioKit", "QotaFolioModel", "Testing"],
    importFix: "The vault's tests run it on the item store in memory, with a network and a catalog made for the test, and need nothing else.",
    calls: [
      { call: "AppIdentity.current", pattern: /\bAppIdentity\.current\b/g, fix: "A test of the vault reaches no identity's Keychain. It hands the vault the item store in memory." },
      { call: "Date()", pattern: /\bDate\s*\(\s*\)|\bDate\.now\b/g, fix: "A test of the vault hands it a clock that stands where the test says." },
    ],
  },
];
