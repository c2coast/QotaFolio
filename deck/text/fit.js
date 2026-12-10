// Fitting text to a width: how many lines it takes, and where it is cut when it is too long.
// Pure: the page's measure comes in as an argument, `measure(text) -> width`, with the font already bound,
// so a test can give every letter one fixed width and work each answer out by hand.

const segmenter = typeof Intl !== "undefined" && Intl.Segmenter ? new Intl.Segmenter(undefined, { granularity: "grapheme" }) : null;

// The letters a person sees, so a cut never splits an emoji or an accent.
export const graphemes = (text) => (segmenter ? Array.from(segmenter.segment(text), (part) => part.segment) : Array.from(text));

const TRAILING = /[\s,;:·–-]+$/;
const LEADING = /^[\s,;:·–-]+/;

// Two pieces with an ellipsis between them, the punctuation at the join dropped.
export const joinCut = (start, end) => `${start.replace(TRAILING, "")}…${end.replace(LEADING, "")}`;

// How many lines a paragraph takes at this width, as the browser wraps it: at spaces, then anywhere in a word that is wider than a line.
// At no width no number of lines holds it: Infinity, which every caller reads as "does not fit".
export function lineCount(text, width, measure) {
  if (!(width > 0)) return Infinity;
  const space = measure(" ");
  let lines = 1;
  let used = 0;
  for (const word of text.split(" ")) {
    let wide = measure(word);
    if (used === 0) {
      while (wide > width) {
        lines += 1;
        wide -= width;
      }
      used = wide;
    } else if (used + space + wide <= width) {
      used += space + wide;
    } else {
      lines += 1;
      while (wide > width) {
        lines += 1;
        wide -= width;
      }
      used = wide;
    }
  }
  return lines;
}

// The text cut at its end, with an ellipsis, at a word when one is near. A text that fits comes back as it is.
export function fitEnd(text, width, measure) {
  if (measure(text) <= width) return text;
  const letters = graphemes(text);
  let low = 0;
  let high = letters.length;
  while (low < high) {
    const mid = (low + high + 1) >> 1;
    if (measure(`${letters.slice(0, mid).join("").trimEnd()}…`) <= width) low = mid;
    else high = mid - 1;
  }
  let kept = letters.slice(0, low).join("");
  const space = kept.lastIndexOf(" ");
  if (space > kept.length * 0.6) kept = kept.slice(0, space);
  return `${kept.replace(TRAILING, "")}…`;
}

// The text cut in the middle, with an ellipsis, keeping both ends: names differ at both ends, paths at their file.
// It tries whole words at both ends first, then the start of the text and its last word whole, then the start at a word,
// then letters at both ends. It never returns nothing: at the least the first letters and an ellipsis.
export function fitMiddle(text, width, measure) {
  if (measure(text) <= width) return text;
  const words = text.split(" ").filter(Boolean);
  const count = words.length;
  let best = null;
  if (count > 2) {
    for (let head = 1; head < count; head++) {
      for (let tail = 1; head + tail < count; tail++) {
        const cut = joinCut(words.slice(0, head).join(" "), words.slice(count - tail).join(" "));
        if (measure(cut) > width) continue;
        const score = cut.length - Math.abs(head - tail) * 0.5;
        if (!best || score > best.score) best = { cut, score };
      }
    }
  }
  if (best) return best.cut;

  const letters = graphemes(text);
  if (count > 1) {
    const last = words[count - 1];
    let kept = 0;
    while (kept < letters.length && measure(joinCut(letters.slice(0, kept + 1).join(""), last)) <= width) kept += 1;
    if (kept >= 3) return joinCut(letters.slice(0, kept).join(""), last);
    const ended = fitEnd(text, width, measure);
    if (graphemes(ended).length >= 4) return ended;
  }

  const around = (total) => {
    const front = Math.ceil(total * 0.5);
    return joinCut(letters.slice(0, front).join(""), letters.slice(letters.length - (total - front)).join(""));
  };
  let low = 0;
  let high = letters.length;
  while (low < high) {
    const mid = (low + high + 1) >> 1;
    if (measure(around(mid)) <= width) low = mid;
    else high = mid - 1;
  }
  if (low >= 5) return around(low);
  let kept = 1;
  while (kept < letters.length && measure(`${letters.slice(0, kept + 1).join("")}…`) <= width) kept += 1;
  return `${letters.slice(0, kept).join("").trimEnd()}…`;
}
