// Where the pointer is reaches the panel's list. The list draws the keyboard's ring, and the pointer's return hides it
// (app/views/panel/list/KeyboardRing.swift). A card that scrolls or grows under a pointer that lies still is no return,
// so the list asks where the pointer is: at each arrow key, at Return or Space, and as the pointer comes over a card.
// The place comes from the Mac: PanelMac reads it, the panel's controller hands it to the root, the root sets it in the
// environment, and the list takes it from there and calls it.
//
// Of these links the Swift tests hold one, the root's hand to the content (PanelHandedTests). The rules of the ring are
// tested on places that a test writes (app/views/panel/tests/), and no tool brings a key or the pointer to the list. With
// one of the other links cut every test passes, and the ring stays when the pointer comes back, or goes when a card comes
// under a pointer that lies still. So this rule reads the wires where they are laid.
import { wiring } from "./wiring.mjs";

const MAC = "app/views/panel/window/PanelMac.swift";
const CONTROLLER = "app/views/panel/window/MenuBarPanelController.swift";
const ROOT = "app/views/panel/window/PanelRoot.swift";
const LIST = "app/views/panel/list/AccountListView.swift";

wiring({
  name: "the panel's list is told where the pointer is",
  rule: "checks/pointer-wire.test.mjs",
  where: "the pointer's place goes from the Mac to the panel's list",
  parts: [
    {
      path: MAC,
      within: "public static var live: PanelMac",
      needs: "pointer: { NSEvent.mouseLocation }",
      fix: "Give the app's PanelMac the Mac's own pointer, or the list takes it for one that lies still.",
    },
    {
      path: CONTROLLER,
      within: "self.makeHostingController =",
      needs: "pointer: controller.mac.pointer",
      fix: "Hand PanelRoot the pointer of the Mac that this controller was given.",
    },
    {
      path: ROOT,
      within: "public var body: some View",
      needs: ".environment(\\.pointerOnScreen, pointer)",
      fix: "Hand the root's pointer to the views in the panel.",
    },
    {
      path: LIST,
      within: "struct AccountListView: View",
      needs: "@Environment(\\.pointerOnScreen) private var pointer",
      fix: "Take the pointer that the panel hands over, or the list takes it for one that lies still.",
    },
    {
      path: LIST,
      within: ".onHover",
      needs: "ring.pointerEnters(at: pointer())",
      fix: "Tell the ring where the pointer is as it comes over a card, or the ring never goes when the pointer comes back.",
    },
    {
      path: LIST,
      within: ".onMoveCommand",
      needs: "pointer: pointer()",
      fix: "Tell the ring where the pointer lies at an arrow key, or a card that comes under it hides the ring.",
    },
    {
      path: LIST,
      within: ".onKeyPress(keys: [.return, .space], phases: .down)",
      needs: "pointer: pointer()",
      fix: "Tell the ring where the pointer lies at Return or Space, or a card that comes under it hides the ring.",
    },
  ],
});
