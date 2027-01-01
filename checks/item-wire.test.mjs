// The menu bar's item, the batteries, is joined to the rest of the app by lines of `ProductionAppRuntime`: the panel that a
// click opens, what the item hears as the panel opens, the panel's key, Uninstall, a second launch and the quit. With any
// one of these lines gone the app builds and every Swift test passes. The scenarios of tools/signin-places pass too,
// because its bench writes its own copies of these lines. So this rule reads the wires where they are laid.
import { wiring } from "./wiring.mjs";

const RUNTIME = "Sources/App/Composition/Production/ProductionAppRuntime.swift";
const MAKE = "static func make(on edges: AppEdges, log: ProductionRedactingLogger) async -> ProductionAppRuntime";

wiring({
  name: "the menu bar's item is joined to the panel, its key, Uninstall, a second launch and the quit",
  rule: "checks/item-wire.test.mjs",
  where: "the item is joined to the rest of the app",
  parts: [
    {
      path: RUNTIME,
      within: MAKE,
      needs: "statusSurface.panel = panelController",
      fix: "Hand the item the panel, or a click on the batteries does nothing.",
    },
    {
      path: RUNTIME,
      within: MAKE,
      needs: "onPanelShown: { [weak statusItem] in statusItem?.panelDidBecomeVisible() }",
      fix: "Tell the item that the panel opened, or the times in the hover over the batteries are old while the panel is open.",
    },
    {
      path: RUNTIME,
      within: MAKE,
      needs: "panelShortcut.activate { [weak statusItem] in statusItem?.togglePanel() }",
      fix: "Have the panel's key toggle the panel through the item, or the person presses his key and nothing happens.",
    },
    {
      path: RUNTIME,
      within: MAKE,
      needs: "removeStatusItem: { statusItem.remove(forgettingPlace: true) }",
      fix: "Hand Uninstall the item's removal with its place forgotten, or the person is left with the batteries after Uninstall, or with their place kept by macOS.",
    },
    {
      path: RUNTIME,
      within: "func revealPrimarySurface()",
      needs: "statusItem.showPanel()",
      fix: "Show the panel from the item, or a person who opens QotaFolio again sees nothing.",
    },
    {
      path: RUNTIME,
      within: "func beginOrdinaryTermination() async",
      needs: "statusItem.remove(forgettingPlace: false)",
      fix: "Take the item away at the quit and keep its place, or the person loses where he put the batteries.",
    },
  ],
});
