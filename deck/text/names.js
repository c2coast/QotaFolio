// The cut of a card's name. A name that must be cut first drops the words at its head that most names on the Deck start
// with, such as "Check the", since they tell no card from another. What is left is cut in the middle at word edges. When
// two names on the Deck would cut to the same letters, the cut keeps a word that only this name has, so the cards stay apart.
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

// How many words at the head of a name more than half of the other names start with too, when two or more do.
// A name keeps one word at least.
export function sharedHead(all, others) {
  const starts = others.map((other) => words(other).map(norm));
  for (let length = all.length - 1; length >= 1; length--) {
    const head = all.slice(0, length).map(norm);
    const sharing = starts.filter((start) => head.every((word, i) => start[i] === word)).length;
    if (sharing >= 2 && sharing * 2 > others.length) return length;
  }
  return 0;
}

// The cut a name takes by its own words and the Deck's: its shared head dropped, then cut in the middle. `head` is how
// many words went.
function plainCut(text, others, width, measure) {
  const all = words(text);
  const head = sharedHead(all, others);
  const base = head ? `…${all.slice(head).join(" ")}` : text;
  return { head, cut: measure(base) <= width ? base : fitMiddle(base, width, measure) };
}

// The name `text` at this width. `rivals` are the other names on the Deck.
export function cutName({ text, rivals = [] }, width, measure) {
  if (measure(text) <= width) return text;
  const { head, cut: plain } = plainCut(text, rivals, width, measure);
  const colliders = rivals.filter((rival, i) => plainCut(rival, [text, ...rivals.filter((_, j) => j !== i)], width, measure).cut === plain);
  if (colliders.length === 0) return plain;

  const all = words(text);
  const count = all.length;
  const theirs = new Set(colliders.flatMap((rival) => words(rival).map(norm)));
  const own = all.map((word, index) => (!theirs.has(norm(word)) && !STOP.has(word.toLowerCase()) ? index : -1)).filter((index) => index >= 0);
  // A word no other card has is the surest: a cut kept by it cannot meet another card's new cut.
  const everyone = new Set(rivals.flatMap((rival) => words(rival).map(norm)));

  let best = null;
  // The shared head stays dropped: the kept words start after it.
  for (const mark of own.filter((index) => index >= head).slice(0, 3)) {
    for (let lead = 0; lead <= Math.min(2, mark - head); lead++) {
      for (let tail = 0; tail <= Math.min(2, count - 1 - mark); tail++) {
        const keep = new Set([mark]);
        for (let i = head; i < head + lead; i++) keep.add(i);
        for (let i = count - tail; i < count; i++) keep.add(i);
        const cut = joinKept(all, keep);
        if (measure(cut) > width) continue;
        const score = cut.length + (keep.has(head) ? 4 : 0) + (keep.has(count - 1) ? 2 : 0) + (everyone.has(norm(all[mark])) ? 0 : 8);
        if (!best || score > best.score) best = { cut, score };
      }
    }
  }
  return best ? best.cut : plain;
}
