// A card of the host's tests' page: a box with its name.
export function cardNode(card) {
  const node = document.createElement("div");
  node.className = "card";
  node.textContent = card.name;
  return node;
}
