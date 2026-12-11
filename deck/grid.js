// The Deck's grid: for n cards in a rectangle, the step, the columns and rows, and each cell.
// The grid is always exact: columns times rows is the step, so a card never moves to a half-empty row.
// Pure: the padding, the gap, the smallest card and the steps come in as arguments.

// The cards the Deck shows: all of them while they fit the largest step, `most`. Past it, cards leave in this order:
// finished, then stopped, then failed, each from the earliest started, and last the working cards that started latest.
// Kit gives the cards in start order, and the cards shown keep it.
const LEAVE = ["finished", "stopped", "failed"];
export function shownCards(cards, most) {
  if (cards.length <= most) return cards;
  const ended = LEAVE.flatMap((state) => cards.filter((card) => card.state === state));
  const working = cards.filter((card) => !LEAVE.includes(card.state)).reverse();
  const leaving = new Set([...ended, ...working].slice(0, cards.length - most));
  return cards.filter((card) => !leaving.has(card));
}

// The smallest step that holds `count` cards. More cards than the largest step get the largest.
export function stepFor(count, steps) {
  return steps.find((step) => step >= count) ?? steps[steps.length - 1];
}

const columnsOf = (step) => Array.from({ length: step }, (_, i) => i + 1).filter((columns) => step % columns === 0);

// The rectangle that `columns` by `rows` cards of the smallest size need.
const rectOf = (columns, rows, { pad, gap, minCard }) => ({
  columns,
  rows,
  width: 2 * pad + columns * minCard.width + (columns - 1) * gap,
  height: 2 * pad + rows * minCard.height + (rows - 1) * gap,
});

// The smallest rectangle of each exact shape of a step, from one column to one row. A rectangle that holds one of them
// gives every card of the step at least the smallest size. No two of them hold each other: more columns are wider and
// shorter. The Deck's window is allowed every size that holds one, so a wide strip and a tall block are both allowed.
export function smallestRects(step, { pad, gap, minCard }) {
  return columnsOf(step).map((columns) => rectOf(columns, step / columns, { pad, gap, minCard }));
}

// The smallest rectangle a step fits in: of every exact shape of the step, the one of least area.
export function smallestRect(step, options) {
  return smallestRects(step, options).reduce((best, shape) => (shape.width * shape.height < best.width * best.height ? shape : best));
}

// `penalty(cardWidth, cardHeight) -> number`, optional, adds to a shape's score what the card's own plan finds wrong
// with it (a head that has to move its model down, no live line). A lower score reads better.
export function createGrid({ pad, gap, minCard, steps, penalty = () => 0 }) {
  const memory = new Map(); // the last columns of each step, so a small change of size does not flip the shape

  function shapes(step, width, height) {
    const innerWidth = width - 2 * pad;
    const innerHeight = height - 2 * pad;
    return columnsOf(step).map((columns) => {
      const rows = step / columns;
      const cardWidth = (innerWidth - (columns - 1) * gap) / columns;
      const cardHeight = (innerHeight - (rows - 1) * gap) / rows;
      const fits = cardWidth >= minCard.width && cardHeight >= minCard.height;
      // A card about 2.6 times wider than tall reads best. A line under about 38 characters reads as broken.
      let score = Math.abs(Math.log(cardWidth / cardHeight / 2.6));
      if (cardWidth < 230) score += (3 * (230 - cardWidth)) / 230;
      if (cardHeight < 64) score += (1.5 * (64 - cardHeight)) / 64;
      if (fits) score += penalty(cardWidth, cardHeight);
      // How far the card is from the smallest: used only when nothing fits.
      const room = Math.min(cardWidth / minCard.width, cardHeight / minCard.height);
      return { columns, rows, cardWidth, cardHeight, fits, score, room };
    });
  }

  function layout(count, width, height) {
    const step = stepFor(count, steps);
    const all = shapes(step, width, height);
    const fitting = all.filter((shape) => shape.fits).sort((a, b) => a.score - b.score);
    // When no shape gives a card of the smallest size, the Deck is smaller than the window allows. The grid stays exact and
    // takes the shape whose cards come closest to the smallest, so the cards are cramped by the least. `fits` says so.
    const best = fitting[0] ?? all.reduce((a, b) => (b.room > a.room ? b : a));
    let chosen = best;
    const before = memory.get(step);
    if (before !== undefined) {
      const same = fitting.find((shape) => shape.columns === before);
      if (same && same.score - best.score < 0.12) chosen = same;
    }
    memory.set(step, chosen.columns);
    const cells = Array.from({ length: step }, (_, i) => ({
      x: pad + (i % chosen.columns) * (chosen.cardWidth + gap),
      y: pad + Math.floor(i / chosen.columns) * (chosen.cardHeight + gap),
    }));
    return { step, columns: chosen.columns, rows: chosen.rows, cardWidth: chosen.cardWidth, cardHeight: chosen.cardHeight, fits: chosen.fits, cells };
  }

  return { layout };
}
