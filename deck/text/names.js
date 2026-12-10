// The cut of a card's name. A name is cut in the middle at word edges. When two names on the Deck would cut to the same
// letters, the cut keeps a word that only this name has, so the cards stay apart.
// Pure: `measure(text) -> width` comes in, with the font already bound.
import { fitMiddle } from "./fit.js";

const STOP = new Set(["the", "a", "an", "and", "of", "for", "on", "in", "to", "its", "with", "·", "-", "—"]);

// A word as it is compared: no case, no possessive, no plural, no punctuation.
export const norm = (word) => word.toLowerCase().replace(/[’']s$/, "").replace(/[:,.;()]+/g, "").replace(/s$/, "");

const words = (text) => text.split(" ").filter(Boolean);

// The words at the places in `keep`, in order, with an ellipsis where words are left out.
function joinKept(all, keep) {
  let cut = "";
  let gap = false;
  all.forEach((word, index) => {
    if (keep.has(index)) {
      cut += (cut ? (gap ? "…" : " ") : gap ? "…" : "") + word;
      gap = false;
    } else {
      gap = true;
    }
  });
  if (gap) cut += "…";
  return cut.replace(/[\s,;:·–-]+…/g, "…").replace(/…[\s,;:·–-]+/g, "…");
}

// The name `text` at this width. `rivals` are the other names on the Deck.
export function cutName({ text, rivals = [] }, width, measure) {
  if (measure(text) <= width) return text;
  const plain = fitMiddle(text, width, measure);
  const colliders = rivals.filter((rival) => fitMiddle(rival, width, measure) === plain);
  if (colliders.length === 0) return plain;

  const all = words(text);
  const count = all.length;
  const theirs = new Set(colliders.flatMap((rival) => words(rival).map(norm)));
  const own = all.map((word, index) => (!theirs.has(norm(word)) && !STOP.has(word.toLowerCase()) ? index : -1)).filter((index) => index >= 0);
  // A word no other card has is the surest: a cut kept by it cannot meet another card's new cut.
  const everyone = new Set(rivals.flatMap((rival) => words(rival).map(norm)));

  let best = null;
  for (const mark of own.slice(0, 3)) {
    for (let head = 0; head <= Math.min(2, mark); head++) {
      for (let tail = 0; tail <= Math.min(2, count - 1 - mark); tail++) {
        const keep = new Set([mark]);
        for (let i = 0; i < head; i++) keep.add(i);
        for (let i = count - tail; i < count; i++) keep.add(i);
        const cut = joinKept(all, keep);
        if (measure(cut) > width) continue;
        const score = cut.length + (keep.has(0) ? 4 : 0) + (keep.has(count - 1) ? 2 : 0) + (everyone.has(norm(all[mark])) ? 0 : 8);
        if (!best || score > best.score) best = { cut, score };
      }
    }
  }
  return best ? best.cut : plain;
}
