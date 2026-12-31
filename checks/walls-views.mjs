import { pure } from "./pure.mjs";

// The walls of what every view of the app leans on, whichever surface draws it: the marks, the identifiers and the voice, what
// a surface hands the views in it, with the slot for a sentence that the panel's questions and a sign-in's form share, and
// what the panel and Settings both draw of an account.
// walls.mjs takes these rows beside its own. The panel's sizes are the panel's, in app/views/panel/.

// What a view may not reach. The walls of a sign-in's views, in walls-signin.mjs, refuse the same.
export const window = {
  call: "a window or an event",
  pattern: /\b(NSWindow\w*|NSPanel|NSApp|NSApplication|NSScreen|NSEvent|NSWorkspace)\b/g,
  fix: "A view is drawn by the surface that holds it. The panel's controller and Settings' presenter own the windows.",
};

export const views = [
  {
    folder: "app/views/accessibility/",
    imports: ["Kit", "SwiftUI"],
    importFix: "What VoiceOver is told is an identifier made from Kit's account id, or a sentence that a view hands over, which SwiftUI speaks. It needs nothing else.",
    calls: [...pure("What VoiceOver is told"), window],
  },
  {
    folder: "app/views/accounts/",
    imports: ["Kit", "SwiftUI"],
    importFix: "What the panel and Settings both draw of an account, the items of its menu and why a press did nothing, is handed its items or its sentence, which is set in the design values. It needs nothing else.",
    calls: [...pure("What both surfaces draw of an account"), window],
  },
  {
    folder: "app/views/brand/",
    imports: ["AppKit", "Kit", "SwiftUI"],
    importFix: "A mark is an image of the app's asset catalog, by the name that Kit's provider gives, and AppKit says which bundle holds it. It needs nothing else.",
    calls: [...pure("A mark"), window],
  },
  {
    folder: "app/views/surface/",
    imports: ["SwiftUI"],
    importFix: "What a surface hands its views goes through SwiftUI's environment: the app's clock, the app's browser, whether the surface is on screen, where the pointer is, and how to open Settings and to quit. The slot for a sentence is handed its words. Neither needs anything else.",
    calls: [...pure("What a surface hands its views"), window],
  },
];
