// The Deck: one card for each agent that the session's main loop launched, twenty at most, in an exact grid that fills
// the page. Kit says what a card says. The page says how it fits, by the width of a text and the size of the Deck, and
// which cards leave past twenty (`shownCards`).
// The app calls `show(cards)` with Kit's cards, as their JSON or its value, at most once a display frame. The page
// redraws only the cards whose value or size changed. Motion is CSS and never waited on: a card fades in through
// `@starting-style`, fades out and is removed, and when the grid changes shape the cards travel together to their new
// places. A value that changes moves nothing. Under `data-motion="reduce"` on the root nothing moves at all.
import { drawCard, penaltyOf, headOf } from "./card.js";
import { el } from "./dom.js";
import { createGrid, shownCards, smallestRects, stepFor } from "./grid.js";
import { measureOf } from "./text/measure.js";
import { grid, motion } from "./tokens.js";

const root = document.querySelector(".deck");
const layoutOf = createGrid({
  pad: grid.padding,
  gap: grid.gap,
  minCard: { width: grid.smallestCardWidth, height: grid.smallestCardHeight },
  steps: grid.steps,
  penalty: penaltyOf(measureOf),
}).layout;

const cards = new Map(); // key -> { node, content, x, y, width, height, drawn }
let places = [];
let shown = [];
let shapeKey = "";

const reduced = () => document.documentElement.dataset.motion === "reduce";

function enter(key) {
  const content = el("div", { classes: ["content"] });
  const node = el("div", { classes: ["card"], attrs: { "data-card": key } }, [el("div", { classes: ["plate"] }), content]);
  root.append(node);
  return { node, content, drawn: "" };
}

function leave(key, card) {
  cards.delete(key);
  card.node.removeAttribute("data-card");
  if (reduced() || !root.hasAttribute("data-live")) return card.node.remove();
  card.node.setAttribute("data-leaving", "");
  setTimeout(() => card.node.remove(), motion.leave.duration + 30);
}

// A card that keeps its key and changes its place goes there from where it was: the plate stretches, the words slide.
function travel(card, x, y, width, height) {
  const options = { duration: motion.travel.duration, easing: motion.travel.curve };
  const [dx, dy] = [card.x - x, card.y - y];
  card.node.firstChild.animate([{ transform: `translate(${dx}px, ${dy}px) scale(${card.width / width}, ${card.height / height})` }, { transform: "none" }], options);
  card.content.animate([{ transform: `translate(${dx}px, ${dy}px)` }, { transform: "none" }], options);
}

function place(node, x, y, width, height) {
  node.style.transform = `translate(${x}px, ${y}px)`;
  node.style.width = `${width}px`;
  node.style.height = `${height}px`;
}

function draw(list) {
  const keys = new Set(list.map((card) => card.key));
  for (const [key, card] of cards) if (!keys.has(key)) leave(key, card);
  if (list.length === 0) {
    for (const node of places) node.remove();
    places = [];
    shapeKey = "";
    return;
  }
  const layout = layoutOf(list.length, root.clientWidth, root.clientHeight);
  const width = Math.round(layout.cardWidth);
  const height = Math.round(layout.cardHeight);
  const key = `${layout.columns}x${layout.rows}@${width}x${height}`;
  const moving = shapeKey !== "" && key !== shapeKey && !reduced() && root.hasAttribute("data-live");
  const names = list.map((card) => card.name);
  const head = headOf(list, measureOf);
  const together = `${head.reference}\n${head.percent}\n${names.join("\n")}`;

  list.forEach((value, i) => {
    let card = cards.get(value.key);
    if (!card) {
      card = enter(value.key);
      cards.set(value.key, card);
    }
    const x = Math.round(layout.cells[i].x);
    const y = Math.round(layout.cells[i].y);
    if (card.x !== x || card.y !== y || card.width !== width || card.height !== height) {
      if (moving && card.x !== undefined) travel(card, x, y, width, height);
      place(card.node, x, y, width, height);
      Object.assign(card, { x, y, width, height });
    }
    const drawn = `${width}x${height}\n${together}\n${JSON.stringify(value)}`;
    if (card.drawn === drawn) return;
    const rivals = names.filter((_, j) => j !== i);
    const next = drawCard(value, { width, height, rivals, head }, measureOf);
    card.content.replaceWith(next.content);
    card.content = next.content;
    card.drawn = drawn;
    card.node.setAttribute("data-state", value.state);
    card.node.setAttribute("data-form", next.form);
    card.node.setAttribute("data-scale", next.scale);
  });

  // The empty places of the step, under the cards.
  const empty = layout.step - list.length;
  while (places.length > empty) places.pop().remove();
  while (places.length < empty) {
    const node = el("div", { classes: ["place"], attrs: { "data-place": "" } }, [el("div", { classes: ["plate"] })]);
    root.prepend(node);
    places.push(node);
  }
  places.forEach((node, j) => place(node, Math.round(layout.cells[list.length + j].x), Math.round(layout.cells[list.length + j].y), width, height));
  shapeKey = key;

  // From the second push on, a new card fades in. The first push draws the Deck as it is, with no fade.
  if (!root.hasAttribute("data-live")) {
    void root.offsetHeight;
    root.setAttribute("data-live", "");
  }
}

// The one way in. `value` is Kit's cards: `{ cards: [...] }`, or its JSON. The Deck draws at most its largest step of them,
// as `shownCards` in grid.js chooses. It answers the smallest sizes of the Deck for the cards it now shows: the smallest
// rectangle of each exact shape of their step, at the card that still says its name. The Deck's window holds one of them.
export function show(value) {
  const parsed = typeof value === "string" ? JSON.parse(value) : value;
  shown = shownCards(parsed?.cards ?? [], grid.steps[grid.steps.length - 1]);
  draw(shown);
  return { smallest: smallestOf(shown.length) };
}

const smallestOf = (count) =>
  smallestRects(stepFor(count, grid.steps), {
    pad: grid.padding,
    gap: grid.gap,
    minCard: { width: grid.namedCardWidth, height: grid.namedCardHeight },
  }).map(({ width, height }) => ({ width, height }));

addEventListener("resize", () => draw(shown));
