// How high the panel's slab may be reaches both the panel's content and its window. `PanelStand` works out the height and the
// window's frame together (app/views/panel/place/PanelStand.swift), and `layoutPanel` hands each on by a line of its own: the
// height to the content, through `SlabCeiling`, and the frame to the window. With the content's line gone, the content on a
// short screen is higher than its window, and part of the panel is off the screen.
//
// The Swift tests hold the values, and what the content does with a height that a test hands it. tools/signin-places runs
// `layoutPanel` on screens of several rooms, and no landing runs that by itself. With either line cut every Swift test
// passes. So this rule reads the wires where they are laid.
import { wiring } from "./wiring.mjs";

const MAC = "app/views/panel/window/PanelMac.swift";
const LAYOUT = "private func layoutPanel(_ panel: MenuBarPanel, relativeTo button: NSStatusBarButton?, under ceiling: SlabCeiling, rowShows: Bool)";

wiring({
  name: "the panel's content and its window are told how high the slab may be",
  rule: "checks/slab-wire.test.mjs",
  where: "the slab's height goes to the panel's content and its frame to the window",
  parts: [
    {
      path: MAC,
      within: LAYOUT,
      needs: "ceiling.take(stand.slabHeight)",
      fix: "Tell the content how high the slab may be, or on a short screen it is higher than its window and part of the panel is off the screen.",
    },
    {
      path: MAC,
      within: LAYOUT,
      needs: "panel.setFrame(stand.window, display: true)",
      fix: "Move the window to where PanelStand says, or the panel does not stand under the batteries.",
    },
  ],
});
