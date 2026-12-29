// The walls of the panel's preferences, the folders of app/settings/ that hold one choice of the person's each: how tall
// the panel's cards are. The walls of the older folders of app/settings/ are in walls.mjs, and the rules of the walls
// are at its head.

export const settings = [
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
