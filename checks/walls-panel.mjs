import { pure } from "./pure.mjs";
import { rules } from "./walls-deck.mjs";
import { window } from "./walls-views.mjs";

// The walls of the parts of the panel, each in a folder of app/views/panel/: what the panel's content says, the list, a card,
// the questions, the footer, the rules of the panel's window, and the window itself. walls.mjs takes these rows beside its own.
// What stands in the folders of the parts is what each part decides, as values with no view, and the views that draw it, but
// for `place/`, which holds values alone. In `window/` stands the window that holds the views, with its controller, and
// `PanelMac.swift` there has a row of its own.

// Values and views come by the time in different ways. This serves the folders of the parts, app/views/panel/ itself and
// window/, which draws nothing but `PanelRoot`.
const clock = (who) => `${who} reads no clock of the Mac. A value takes now as a parameter, and a view reads the app's clock, \`appClock\` in the environment, where it reads the store.`;

export const drawn = (who) => pure(who).map((rule) => (rule.call === "Date()" ? { ...rule, fix: clock(who) } : rule));

const part = (folder, who, imports, importFix) => ({
  folder: `app/views/panel/${folder}/`,
  imports,
  importFix,
  calls: [...drawn(who), window],
});

// What a breach of the rules of the panel's window says, where the Deck's sentence would be wrong for them.
const placeFixes = new Map([
  ["a clock", "Take the time as a parameter."],
  ["a window", "What touches the panel's window is in app/views/panel/window/."],
]);

export const panel = [
  part("content", "What the panel's content says", ["Foundation", "Graph", "Kit", "SwiftUI"],
    "When the open panel speaks and in which words comes from the moment, the store's Refresh and the account's name, and the note about the Keychain's sign-ins from the catalog's fact and the list's state. Its views draw, on what they are handed, the body that the catalog's state calls for, with the row about hidden batteries above it and the Keychain's note inside it, and need nothing else."),
  part("footer", "What the footer says", ["Foundation", "Graph", "Kit", "SwiftUI"],
    "What the footer offers comes from whether there is an account, and its time from the store's readings in Kit's time words. Its view draws that in the design values, and needs nothing else."),
  part("card", "What a card shows", ["Graph", "Kit", "SwiftUI"],
    "What a card shows comes from Kit's AccountNow and the face that the card has. Its views draw that in the design values and press what they are handed, and need nothing else."),
  part("question", "What the panel's questions decide", ["Foundation", "Kit", "SwiftUI"],
    "Whether a typed name can be saved comes from the letters in the field. The views ask the question in the cards' place and press what they are handed, and need nothing else."),
  part("list", "What the panel's list decides", ["Foundation", "Kit", "SwiftUI"],
    "When the list scrolls, what the keys and the pointer do to the ring, how the cards part and when the clock ticks come from places, sizes and times that the list hands over. Beside those values stand the list's view, which draws the cards, what keeps each account's standing between frames and what runs the panel's clock on the app's clock. They need nothing else."),
  {
    folder: "app/views/panel/place/",
    imports: ["CoreGraphics"],
    importFix: "Where the panel's window stands is a value, worked out from the batteries' button, the room on the screen and whether the row about hidden batteries shows, in the geometry of CoreGraphics. So is what a click or a key is to the open panel, worked out from what it is and whose window it is for. What the answers do to the Mac is in app/views/panel/window/.",
    calls: rules("A rule of the panel's window").map((rule) => ({ ...rule, fix: placeFixes.get(rule.call) ?? rule.fix })),
  },
  {
    folder: "app/views/panel/window/",
    imports: ["AppKit", "Observation", "SwiftUI"],
    importFix: "The panel's window is AppKit's, its root is a SwiftUI view that it hosts, and its controller watches the step of a sign-in through Observation. What it does to the Mac is a function of PanelMac, which tools/signin-places replaces. Where the window stands and what a click or a key is to it are values in app/views/panel/place/. It needs nothing else.",
    calls: drawn("The panel's window"),
  },
  {
    folder: "app/views/panel/window/PanelMac.swift",
    imports: ["AppKit"],
    importFix: "What the panel does to the Mac is a call of AppKit's, and tools/signin-places replaces the functions that make it. It needs nothing else.",
    calls: [
      ...drawn("What the panel does to the Mac"),
      { call: "the step of a sign-in", pattern: /\bactiveFlow\b|\bAccountFlowPhase\b/g, fix: "What is here carries out and decides nothing about a sign-in. The rules in app/views/signin/place/ say what to do, and MenuBarPanelController reads the step and calls the functions." },
    ],
  },
];
