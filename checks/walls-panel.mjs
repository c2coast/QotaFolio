import { pure } from "./pure.mjs";
import { window } from "./walls-views.mjs";

// The walls of the parts of the panel, each in a folder of app/views/panel/: what the panel's content says, the list, a card,
// the questions and the footer. walls.mjs takes these rows beside its own. What stands in them is what each part decides, as
// values with no view, and the views of Sources/QotaFolioKit/Dropdown/ ask it. So no row has SwiftUI, until a view moves in.

const part = (folder, who, imports, importFix) => ({
  folder: `app/views/panel/${folder}/`,
  imports,
  importFix: `${importFix} It is a value, which the view asks, and it needs nothing else.`,
  calls: [...pure(who), window],
});

export const panel = [
  part("content", "What the panel's content says", ["Foundation", "Kit"],
    "When the open panel speaks and in which words comes from the moment, the store's Refresh and the account's name, and the note about the Keychain's sign-ins from the catalog's fact and the list's state."),
  part("footer", "What the footer says", ["Foundation", "Kit"],
    "What the footer offers comes from whether there is an account, and its time from the store's readings in Kit's time words."),
  part("card", "What a card shows", ["Kit"],
    "What a card shows comes from Kit's AccountNow and the face that the card has."),
  part("question", "What the panel's questions decide", ["Foundation"],
    "Whether a typed name can be saved comes from the letters in the field."),
  part("list", "What the panel's list decides", ["Foundation"],
    "When the list scrolls, what the keys and the pointer do to the ring, how the cards part and when the clock ticks come from places, sizes and times that the list hands over."),
];
