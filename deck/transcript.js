// The transcript: whole units, newest at the bottom, the block centred in its space.
// It fills from the newest unit back and keeps each unit whole while it fits. A block of prose that does not fit whole
// keeps its last sentences that do, so the top edge always starts at the start of a sentence. Only one sentence taller
// than the space is cut, from its start, with an ellipsis at its end. The newest action may wrap to three lines under a
// hanging verb, and the newest notice, or a failure's reason, may take three lines.
// The plan is pure: `measureOf(font) -> (text) -> width` comes in. Units are Kit's, and `failure`, the card's reason.
import { el } from "./dom.js";
import { fitEnd, fitMiddle, lineCount } from "./text/fit.js";

// The browser wraps a little earlier than the canvas measures: a line is planned this much narrower than it is drawn.
const slack = (z) => z.sf * 0.4;

// The gaps of an action's line, in its own font size: after the verb, before the result, before the count.
const VERB_GAP = 0.6;
const RESULT_GAP = 0.7;
const COUNT_GAP = 0.5;

const objectText = (object) => {
  if (!object) return "";
  if (object.files) return object.files.join(", ");
  return object.path ?? object.command ?? object.text ?? "";
};

// File names as many as fit, then the count of the rest: `a.ts, b.ts +3`.
export function fitFiles(files, room, measure) {
  let kept = files.length;
  const listed = (k) => files.slice(0, k).join(", ") + (k < files.length ? ` +${files.length - k}` : "");
  while (kept > 1 && measure(listed(kept)) > room) kept -= 1;
  if (measure(listed(kept)) <= room) return listed(kept);
  const more = files.length > 1 ? ` +${files.length - 1}` : "";
  return fitMiddle(files[0], room - measure(more), measure) + more;
}

// One action on one line, or, with `wrapLines` of 2 or 3, on that many under its hanging verb when its object is words.
// A result that does not fit is dropped first, unless it is a failure. A path is cut in the middle; anything else at its end.
export function planAction(unit, width, measure, em, wrapLines = 0) {
  const count = unit.count > 1 ? `×${unit.count}` : "";
  const verbWidth = measure(unit.verb) + em * VERB_GAP;
  const base = { verb: unit.verb, count, failed: Boolean(unit.failed), running: Boolean(unit.running) };
  if (wrapLines >= 2 && unit.object?.text !== undefined) {
    const full = [unit.object.text, unit.result, count].filter(Boolean).join(" ");
    const lines = lineCount(full, width - verbWidth - em * RESULT_GAP, measure);
    if (lines >= 2 && lines <= wrapLines) return { ...base, object: unit.object.text, result: unit.result ?? "", lines, hang: verbWidth, wrap: true, cut: false };
  }
  const whole = objectText(unit.object);
  let room = width - verbWidth - (count ? measure(count) + em * COUNT_GAP : 0) - 2;
  let result = unit.result ?? "";
  if (result && !unit.failed && measure(whole) + em * RESULT_GAP + measure(result) > room) result = "";
  if (result) room -= em * RESULT_GAP + measure(result);
  let object = whole;
  if (unit.object?.files) object = measure(whole) <= room ? whole : fitFiles(unit.object.files, room, measure);
  else if (unit.object?.path) object = fitMiddle(whole, room, measure);
  else if (whole) object = fitEnd(whole, room, measure);
  return { ...base, object, result, lines: 1, hang: 0, wrap: false, cut: !unit.object?.files && object !== whole };
}

const noticeText = (unit) => (unit.count > 1 ? `${unit.text} ×${unit.count}` : unit.text);

// Which units the transcript shows in `height`, and how: `{ items, lines }`, items oldest first.
export function planTranscript(units, { z, fonts, width, height, measureOf }) {
  const cap = Math.floor(height / z.sl);
  if (cap <= 0 || units.length === 0) return { items: [], lines: 0 };
  const prose = measureOf(fonts.prose);
  const notice = measureOf(fonts.notice);
  const action = measureOf(fonts.action);
  const wrapWidth = width - slack(z);
  const picked = [];
  let used = 0;

  for (let i = units.length - 1; i >= 0 && used < cap; i--) {
    const unit = units[i];
    const left = cap - used;
    const newest = picked.length === 0;
    if (unit.kind === "prose") {
      const sentences = unit.sentences ?? [];
      if (sentences.length === 0) continue;
      const all = sentences.join(" ");
      const lines = lineCount(all, wrapWidth, prose);
      if (lines <= left) {
        picked.push({ kind: "prose", text: all, lines, old: !unit.newest, cut: false });
        used += lines;
        continue;
      }
      let take = null;
      for (let from = sentences.length - 1; from >= 0; from--) {
        const text = sentences.slice(from).join(" ");
        const need = lineCount(text, wrapWidth, prose);
        if (need > left) break;
        take = { text, lines: need };
      }
      if (take) picked.push({ kind: "prose", ...take, old: !unit.newest, cut: false });
      else picked.push({ kind: "prose", text: sentences[sentences.length - 1], lines: left, old: !unit.newest, cut: true });
      break;
    }
    if (unit.kind === "action") {
      let plan = planAction(unit, width, action, z.af);
      if (newest && left >= 2 && plan.cut) {
        const wrapped = planAction(unit, width, action, z.af, Math.min(3, left));
        if (wrapped.wrap) plan = wrapped;
      }
      picked.push({ kind: "action", ...plan });
      used += plan.lines;
      continue;
    }
    // A notice, or a failure's reason: the newest is read whole, up to three lines; an older one takes one line.
    const full = unit.kind === "failure" ? unit.text : noticeText(unit);
    const need = lineCount(full, wrapWidth, notice);
    const lines = newest && left >= 2 ? Math.min(need, 3, left) : 1;
    const text = lines > 1 ? full : fitEnd(full, width - 2, notice);
    picked.push({ kind: unit.kind === "failure" ? "failure" : "notice", text, lines, cut: lines > 1 ? need > lines : text !== full });
    used += lines;
  }
  return { items: picked.reverse(), lines: used };
}

const unitAttrs = (kind, cut) => ({ "data-part": "unit", "data-kind": kind === "failure" ? "notice" : kind, ...(cut ? { "data-cut": "" } : {}) });

function drawAction(item) {
  const parts = [el("span", { classes: ["verb"], text: item.verb })];
  if (item.object) parts.push(el("span", { classes: ["object"], text: item.object }));
  if (item.result) parts.push(el("span", { classes: ["result", ...(item.failed ? ["bad"] : [])], text: item.result }));
  if (item.count) parts.push(el("span", { classes: ["count"], text: item.count }));
  const attrs = { ...unitAttrs("action", item.cut), ...(item.running ? { "data-running": "" } : {}) };
  const vars = item.wrap ? { "--hang": `${item.hang.toFixed(1)}px`, "--lines": item.lines } : {};
  return el("div", { classes: ["unit", "action", ...(item.wrap ? ["wrap"] : [])], attrs, vars }, parts);
}

// The nodes of a planned transcript. Each unit is held to its planned lines, so a wrap the canvas did not foresee ends
// in an ellipsis inside the unit instead of pushing the block out of its space.
export function drawTranscript(plan) {
  return plan.items.map((item) => {
    if (item.kind === "action") return drawAction(item);
    const vars = { "--lines": item.lines };
    if (item.kind === "prose") return el("div", { classes: ["unit", "prose", ...(item.old ? ["old"] : [])], attrs: { ...unitAttrs("prose", item.cut), dir: "auto" }, vars, text: item.text });
    if (item.kind === "failure") return el("div", { classes: ["unit", "failure"], attrs: { ...unitAttrs("failure", item.cut), dir: "auto" }, vars }, [el("span", { attrs: { "data-part": "failure" }, text: item.text })]);
    return el("div", { classes: ["unit", "notice"], attrs: { ...unitAttrs("notice", item.cut), dir: "auto" }, vars, text: item.text });
  });
}
