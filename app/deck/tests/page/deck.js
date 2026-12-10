// The host's tests' entry module. It keeps the value show was handed, and what the root's attributes were when
// the module ran, so a test can read both.
import { cardNode } from "./card.js";

const root = document.getElementById("cards");

export const firstLook = { ...document.documentElement.dataset };
export let shown = null;

export function show(value) {
  shown = value;
  root.replaceChildren(...value.cards.map(cardNode));
}
