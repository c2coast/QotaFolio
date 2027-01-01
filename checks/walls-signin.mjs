import { present, pure } from "./pure.mjs";
import { rules } from "./walls-deck.mjs";
import { window } from "./walls-views.mjs";

// The walls of a sign-in: what every provider's flow is handed, implements and reports, the coordinator that adds,
// reconnects and removes an account, what a person can do to an account wherever it is offered, which accounts he hid,
// the views of a sign-in (what a person reads and hears of it, its steps, its two surfaces, the rules of where it shows
// and what Settings does to the Mac for it), and the vault that keeps what a sign-in brings. walls.mjs takes these rows
// beside its own. Each provider's flow has its wall in walls-providers.mjs.

// What a breach of the rules of where a sign-in shows says, where the Deck's sentence would be wrong for them.
const placeFixes = new Map([
  ["a clock", "Take the time as a parameter."],
  ["a window", "What touches the panel's window is in app/views/panel/window/, and what touches Settings' is in app/views/signin/mac/."],
]);

export const signin = [
  {
    folder: "app/accounts/lifecycle/",
    imports: ["Foundation", "Kit", "Observation"],
    importFix: "Adding, reconnecting and removing an account is done through what the runtime hands in: the list, the polling, the vault, the browser, a clock and each provider's sign-in. The views in app/views/signin/steps/ draw its steps, and app/recorder/ keeps the list.",
    calls: [
      ...pure("Adding, reconnecting and removing an account"),
      { call: "the Keychain", pattern: /\bKeychainTokenStore\b|\bCredentialItemStore\b|\bitemStore\b/g, fix: "The vault keeps the sign-ins. Ask it for performStore, or for deleteTokens." },
      { call: "a token", pattern: /\baccessToken\b|\brefreshToken\b|\bOAuthTokenSet\b/g, fix: "A token stays between the provider's flow and the vault. Hand the ValidAccessToken on whole, to the one who asks the provider." },
      { call: "the reconnect rule's writes", pattern: /\brecordProviderIdentity\b|\bforgetHistory\b/g, fix: "Only Reconnect.settle writes whose account a row is and forgets a history. Call it with the provider's answer." },
      { call: "a clock of its own", pattern: /\bContinuousClock\b|\bSystemMonotonicClock\b|\bTask\.sleep\b/g, fix: "Read the time from the MonotonicClock that the coordinator is handed, and wait with awaitWithinTerminationDeadline." },
    ],
  },
  {
    folder: "app/accounts/actions/",
    imports: ["Foundation", "Kit", "Observation"],
    importFix: "What a person can do to an account is done through the list, the coordinator and the hidden accounts it is handed, and gives back what came of it. A menu, a binding and a motion are the view's.",
    calls: [
      ...pure("What a person can do to an account"),
      { call: "VoiceOver", pattern: /\bAccessibility\w*|\bVoice\b/g, fix: "Give the sentence back, and the place that was pressed says it, because one place speaks where another is silent." },
    ],
  },
  {
    folder: "app/accounts/hidden/",
    imports: ["Foundation", "Kit", "Observation"],
    importFix: "Which accounts are hidden while the app runs is held against the list it is handed, and kept in the defaults it is handed. The switch that hides one is the view's, and the rule that one stays visible is in app/accounts/actions/.",
    calls: [
      ...pure("Which accounts are hidden"),
      { call: "a defaults domain", pattern: /\bUserDefaults\s*\(|\.standard\b/g, fix: "The hidden accounts are kept in the defaults that the code is handed. The app hands it its own." },
    ],
  },
  {
    folder: "app/signin/",
    imports: ["Foundation", "Kit", "Observation"],
    importFix: "What every sign-in flow is handed, implements and reports is a contract: the browser, the clock and the random bytes, the flow itself, its steps and its failures. It names an account by Kit's id, and a provider by Kit's Provider. Beside them are the table of each provider's sign-in, the Base64URL coding and the reader of a field of a sign-in's answer. What reaches the Mac is in app/signin/system/.",
    calls: pure("What a sign-in flow is handed"),
  },
  {
    folder: "app/signin/tests/",
    imports: ["Foundation", "QotaFolioKit", "Testing"],
    importFix: "The tests of what every sign-in shares run it on texts and answers written by hand, and need nothing else.",
    calls: [
      { call: "URLSession", pattern: /\bURLSession\w*/g, fix: "A test of a sign-in reaches no server. Write the answer." },
    ],
  },
  {
    folder: "app/signin/system/",
    imports: ["AppKit", "Foundation"],
    importFix: "The sign-in flows' edges reach the Mac's browser, clock and random bytes, and hand the flows plain values. They need nothing else.",
    calls: [],
  },
  {
    folder: "app/views/signin/",
    imports: ["Foundation", "Kit"],
    importFix: "What a person reads and hears of a sign-in is words and a wait, worked out from the step, Kit's provider and the moment. The views that show and say them are in app/views/signin/steps/.",
    calls: pure("What a person reads and hears of a sign-in"),
  },
  {
    folder: "app/views/signin/steps/",
    imports: ["AppKit", "Kit", "SwiftUI"],
    importFix: "The steps of a sign-in draw what the flow says, in Kit's design values, and hand each press back to it. AppKit is for the clipboard, which takes the code. They need nothing else.",
    calls: [
      { call: "the Mac's clock", pattern: present, fix: "A step reads the time from the app's clock, `appClock` in the environment, which a stage moves." },
      ...pure("A step of a sign-in").filter(({ call }) => call !== "Date()"),
      window,
    ],
  },
  {
    folder: "app/views/signin/surfaces/",
    imports: ["Observation", "SwiftUI"],
    importFix: "A sign-in's two surfaces are the panel and the sheet on Settings: what the panel has to know of Settings to say who has the sign-in, and the sheet's view. The steps they show are in app/views/signin/steps/.",
    calls: [...pure("A surface of a sign-in"), window],
  },
  {
    folder: "app/views/signin/place/",
    imports: ["Foundation"],
    importFix: "Where a sign-in shows is a value, worked out from the step and from what the controller or the view knows. An account comes to it as its name, and what the answer does to the Mac is in app/views/panel/window/ for the panel and in app/views/signin/mac/ for Settings.",
    calls: [
      ...rules("Where a sign-in shows").map((rule) => ({ ...rule, fix: placeFixes.get(rule.call) ?? rule.fix })),
      { call: "the flow itself", pattern: /\bAddFlowPresenting\b|\bactiveFlow\b|\bAccountLifecycleCoordinator\b/g, fix: "A rule takes the step it is handed and gives back what to do. The controller or the view reads the flow, and calls it." },
      { call: "VoiceOver", pattern: /\bAccessibility\w*|\bVoice\b/g, fix: "A rule gives back the sentence. The view says it." },
    ],
  },
  {
    folder: "app/views/signin/mac/",
    imports: ["AppKit", "SwiftUI"],
    importFix: "What Settings does to the Mac for a sign-in is a call of AppKit's or SwiftUI's. Its presenter's calls are functions that tools/signin-places replaces. Countdown and SignInSheet are views that an environment value switches, and the steps and SettingsView use them. It needs nothing else. What the panel does to the Mac is in app/views/panel/window/.",
    calls: [
      { call: "the step of a sign-in", pattern: /\bactiveFlow\b|\bAccountFlowPhase\b/g, fix: "What is here carries out and decides nothing. The rules in app/views/signin/place/ say what to do. Settings' presenter calls the functions, and the steps and SettingsView use Countdown and SignInSheet." },
    ],
  },
  {
    folder: "app/views/signin/tests/",
    imports: ["Foundation", "Kit", "QotaFolioKit", "Testing"],
    importFix: "The tests of what a person reads of a sign-in hold each sentence and each rule of a sign-in's place, written by hand, and need nothing else.",
    calls: [],
  },
  {
    folder: "app/vault/",
    imports: ["Dispatch", "Foundation", "Kit", "Security", "Synchronization"],
    importFix: "The vault keeps the sign-ins in the item store it is handed and refreshes them over the network it is handed. It takes an account's id and its provider from Kit, names each sign-in and its revision itself, and needs no other module.",
    calls: [
      ...pure("The vault"),
      { call: "AppIdentity.current", pattern: /\bAppIdentity\.current\b/g, fix: "The vault takes its Keychain service from the runtime, which derives it from the app's identity." },
      { call: "homeDirectory", pattern: /\bhomeDirectory\w*|\bNSHomeDirectory\b/g, fix: "The vault keeps the sign-ins in the Keychain, and no file." },
    ],
  },
  {
    folder: "app/vault/tests/",
    imports: ["Foundation", "Kit", "QotaFolioKit", "Testing"],
    importFix: "The vault's tests run it on the item store in memory, with a network and a catalog made for the test, and need nothing else.",
    calls: [
      { call: "AppIdentity.current", pattern: /\bAppIdentity\.current\b/g, fix: "A test of the vault reaches no identity's Keychain. It hands the vault the item store in memory." },
      { call: "Date()", pattern: present, fix: "A test of the vault hands it a clock that stands where the test says." },
    ],
  },
];
