// The Deck's grid: exact for every count, never a card under the smallest, and the shapes it takes at the Deck's rectangles.
// Every expected value is worked out by hand: the padding is 8, the gap is 8, the smallest card is 60 by 30.
import assert from "node:assert/strict";
import { test } from "node:test";
import { createGrid, shownCards, smallestRect, smallestRects, stepFor } from "../deck/grid.js";

const STEPS = [3, 5, 8, 10, 12, 15, 18, 20];
const options = { pad: 8, gap: 8, minCard: { width: 60, height: 30 }, steps: STEPS };
const grid = (extra = {}) => createGrid({ ...options, ...extra });

test("a count takes the smallest step that holds it, and no count takes more than the largest", () => {
  assert.deepEqual([1, 3, 4, 5, 6, 8, 9, 11, 13, 16, 19, 20, 25].map((n) => stepFor(n, STEPS)), [3, 3, 5, 5, 8, 8, 10, 12, 15, 18, 20, 20, 20]);
});

test("every count from 1 to 20 fills an exact grid of cards no smaller than 60 by 30, in each of the four rectangles", () => {
  for (const [width, height] of [[1251, 280], [1180, 112], [320, 260], [760, 540]]) {
    const deck = grid();
    for (let count = 1; count <= 20; count++) {
      const g = deck.layout(count, width, height);
      const where = `${count} cards in ${width} by ${height}`;
      assert.equal(g.columns * g.rows, g.step, `${where}: columns times rows is the step`);
      assert.equal(g.step, stepFor(count, STEPS), `${where}: the step`);
      assert.equal(g.cells.length, g.step, `${where}: one cell for each place`);
      assert.ok(g.fits, `${where}: a shape fits`);
      assert.ok(g.cardWidth >= 60 && g.cardHeight >= 30, `${where}: card ${g.cardWidth} by ${g.cardHeight}`);
      const last = g.cells[g.step - 1];
      assert.ok(last.x + g.cardWidth <= width - 8 + 1e-9 && last.y + g.cardHeight <= height - 8 + 1e-9, `${where}: the last cell is inside the padding`);
    }
  }
});

test("the shapes the prototype chose", () => {
  const shape = (count, width, height) => {
    const g = grid().layout(count, width, height);
    return [g.columns, g.rows];
  };
  assert.deepEqual(shape(20, 1251, 280), [5, 4]);
  assert.deepEqual(shape(20, 1180, 112), [10, 2]);
  assert.deepEqual(shape(20, 760, 540), [4, 5]);
  assert.deepEqual(shape(8, 320, 260), [2, 4]);
  assert.deepEqual(shape(5, 1251, 260), [5, 1]);
});

test("20 cards in 1251 by 280 are 240.6 by 60, and the cells step by card plus gap from the padding", () => {
  // Inside the padding the rectangle is 1235 by 264: (1235 - 4 * 8) / 5 = 240.6 and (264 - 3 * 8) / 4 = 60.
  const g = grid().layout(20, 1251, 280);
  assert.equal(g.cardWidth, 240.6);
  assert.equal(g.cardHeight, 60);
  assert.deepEqual(g.cells[0], { x: 8, y: 8 });
  assert.deepEqual(g.cells[1], { x: 8 + 240.6 + 8, y: 8 });
  assert.deepEqual(g.cells[5], { x: 8, y: 8 + 60 + 8 });
});

test("when no shape gives the smallest card, the grid stays exact, takes the shape that comes closest, and says it does not fit", () => {
  // 100 by 60 is 84 by 44 inside the padding. Three in a row are 22.67 by 44, and three in a column are 84 by 9.33.
  // The nearest to 60 by 30 is the row: 22.67 / 60 = 0.378 against 9.33 / 30 = 0.311.
  const g = grid().layout(3, 100, 60);
  assert.equal(g.columns * g.rows, 3);
  assert.deepEqual([g.columns, g.rows, g.fits], [3, 1, false]);
});

test("the shape of a step holds when another shape is only a little better, and changes when it is clearly better", () => {
  // 5 cards in 1251 by 260. Five in a row score |ln(240.6 / 244 / 2.6)| = 0.97. One column scores 2.42 for its shape and 0.51 more
  // for cards under 64 tall: 2.92. A penalty on the row of 2.5 makes the column the better shape by 0.55.
  const wideOnly = (extra) => (width) => (width < 1000 ? extra : 0);
  // A penalty of 1.9 makes the row the better shape by 0.05, which is under 0.12: a grid that took the column keeps it.
  // A penalty of 1.7 makes the row better by 0.25, and the grid moves. A grid with no memory takes the row at 1.9.
  const fresh = createGrid({ ...options, penalty: wideOnly(1.9) });
  let extra = 2.5;
  const memory = createGrid({ ...options, penalty: (width) => (width < 1000 ? extra : 0) });
  assert.equal(memory.layout(5, 1251, 260).columns, 1);
  extra = 1.9;
  assert.equal(memory.layout(5, 1251, 260).columns, 1, "0.05 better is not enough to move");
  extra = 1.7;
  assert.equal(memory.layout(5, 1251, 260).columns, 5, "0.25 better moves");
  assert.equal(fresh.layout(5, 1251, 260).columns, 5, "with no memory the row is the better shape");
});

test("the smallest rectangle a step fits in is the exact shape of least area", () => {
  // For 20: 4 by 5 is 280 by 198, area 55440. 5 by 4 is 348 by 160, 55680. 2 by 10 is 144 by 388, 55872. 10 by 2 is 688 by 84.
  assert.deepEqual(smallestRect(20, options), { columns: 4, rows: 5, width: 280, height: 198 });
  // For 3: one column is 76 by 122, area 9272. Three columns are 212 by 46, 9752.
  assert.deepEqual(smallestRect(3, options), { columns: 1, rows: 3, width: 76, height: 122 });
  // A step laid out in its own smallest rectangle fits, with the cards at the smallest size.
  for (const step of STEPS) {
    const { width, height } = smallestRect(step, options);
    const g = grid().layout(step, width, height);
    assert.ok(g.fits, `step ${step} fits its smallest rectangle`);
  }
});

test("the Deck's smallest sizes are the smallest rectangle of each exact shape of the step, at the card that says its name", () => {
  // A card of 92 by 46, a padding of 8 and a gap of 8: c columns are 16 + 92c + 8(c - 1) wide, r rows 16 + 46r + 8(r - 1) tall.
  const named = { ...options, minCard: { width: 92, height: 46 } };
  const sizes = (step) => smallestRects(step, named).map(({ columns, rows, width, height }) => [columns, rows, width, height]);
  assert.deepEqual(sizes(3), [[1, 3, 108, 170], [3, 1, 308, 62]]);
  assert.deepEqual(sizes(20), [[1, 20, 108, 1088], [2, 10, 208, 548], [4, 5, 408, 278], [5, 4, 508, 224], [10, 2, 1008, 116], [20, 1, 2008, 62]]);
  // Each holds every card of its step at the named card's size, and the grid lays them out there with cards that big.
  for (const step of STEPS) {
    for (const { width, height } of smallestRects(step, named)) {
      const g = createGrid({ ...named }).layout(step, width, height);
      assert.ok(g.fits && g.cardWidth >= 92 && g.cardHeight >= 46, `step ${step} at ${width} by ${height}`);
    }
  }
});

test("more cards than the largest step: finished leave first, then stopped, then failed, each earliest started first, and last the latest working", () => {
  // Kit gives the cards in start order. 24 cards for 20 places: 4 leave.
  const states = { 1: "failed", 3: "finished", 5: "stopped", 7: "failed", 10: "finished", 12: "idle" };
  const cards = Array.from({ length: 24 }, (_, i) => ({ key: `c${i}`, state: states[i] ?? "working" }));
  // The two finished (c3, c10), the stopped (c5), then the earlier failed (c1). Start order is kept.
  const keys = (list) => list.map((card) => card.key);
  assert.deepEqual(keys(shownCards(cards, 20)), keys(cards).filter((k) => !["c1", "c3", "c5", "c10"].includes(k)));
  // 22 at work: the two started last leave. An idle card is at work: its turn ended, and it has not.
  const working = Array.from({ length: 22 }, (_, i) => ({ key: `w${i}`, state: i === 21 ? "idle" : "working" }));
  assert.deepEqual(keys(shownCards(working, 20)), keys(working).slice(0, 20));
  // 21 cards with one failed and one finished: the finished one leaves.
  const one = cards.slice(0, 21);
  assert.equal(shownCards(one, 20).length, 20);
  assert.deepEqual(keys(one).filter((k) => !keys(shownCards(one, 20)).includes(k)), ["c3"]);
  // As many as the places, or fewer, all stay.
  assert.equal(shownCards(cards.slice(0, 20), 20).length, 20);
  assert.deepEqual(shownCards([], 20), []);
});

test("every count, past the largest step too, lays out with a cell for each card shown", () => {
  const deck = grid();
  for (let count = 0; count <= 60; count++) {
    const shown = shownCards(Array.from({ length: count }, (_, i) => ({ key: `k${i}`, state: "working" })), STEPS[STEPS.length - 1]);
    if (shown.length === 0) continue;
    const g = deck.layout(shown.length, 1251, 280);
    assert.ok(g.cells.length >= shown.length, `${count} cards: ${g.cells.length} cells for ${shown.length} shown`);
  }
});
