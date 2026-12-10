// The questions asked of every card the Deck's page draws, by the kept flow and by tools/replay. Each is defined here
// once. They read the page only through its hooks: data-card on a card's root, data-state, and data-part, data-kind and
// data-cut inside it. What a card should say comes from `cards`, the value the page was shown, and a failed agent's
// reason from `reasons`, by card key, in the recording's own words.
//
// The body of an async function, run in the page. It returns `{ questions, cards }`: each question with what it asks,
// and for each card, in the order of the value, its answer to each, "yes", "no", or "-" when the card has nothing to
// show for it, with why for each "no".
//
// "Drawn whole", the measure most questions share: every line of the part's text is drawn inside its card, inside the
// page, and inside each box between them that clips what it holds. A line a box hides, or cuts at its edge, is not.
// A line is measured by its em box, so two lines meet only where their letters would.

const questions = [
  { id: "model", must: true, says: "The model and effort are whole: the label of Kit's model and effort, drawn whole, clear of the name and the percent." },
  { id: "percent", must: true, says: "The percent is there: Kit's percent of the context, drawn whole, clear of the name and the model. Asked only of a card whose value holds a context." },
  { id: "name", must: true, says: "The name is there: Kit's name or a cut of it, whose kept pieces are the name's in order with three letters at least, drawn whole." },
  { id: "live", says: "There is a whole live line: a unit of the transcript that is not cut and is drawn whole. Asked only of a card whose value holds a unit or a failure's reason." },
  { id: "branchSeen", says: "Branch is seen: the bottom part is drawn, with text or a mark of it inside the card. Asked only of a card whose value holds a family." },
  { id: "branchInside", says: "Branch stays inside its card: its box, its every line and its every mark are drawn whole. Asked only of a card whose value holds a family." },
  { id: "branchClear", says: "Branch stays off the transcript: no line of a transcript unit is drawn where Branch is. Asked only of a card whose value holds a family." },
  { id: "failed", must: true, says: "A failed card shows its failure: the word Failed, and the recording's own reason, not cut, both drawn whole. Asked only of a failed card." },
];

const EDGE = 0.5; // the slack of a box's edge, for the rounding of a layout to the pixel
const boxOf = (node) => {
  const r = node.getBoundingClientRect();
  return { left: r.left, top: r.top, right: r.right, bottom: r.bottom };
};
const cut = (a, b) => ({ left: Math.max(a.left, b.left), top: Math.max(a.top, b.top), right: Math.min(a.right, b.right), bottom: Math.min(a.bottom, b.bottom) });
const empty = (r) => r.right - r.left <= EDGE || r.bottom - r.top <= EDGE;
const holds = (outer, r) => r.left >= outer.left - EDGE && r.right <= outer.right + EDGE && r.top >= outer.top - EDGE && r.bottom <= outer.bottom + EDGE;
const meets = (a, b) => !empty(cut(a, b));
const norm = (text) => text.replace(/\s+/g, " ").trim();
const page = { left: 0, top: 0, right: innerWidth, bottom: innerHeight };
const say = (r) => `${Math.round(r.left)},${Math.round(r.top)} to ${Math.round(r.right)},${Math.round(r.bottom)}`;

// The room a node's content is drawn in: the page and its card, cut by each box from the node up to the card that clips.
function roomOf(node, card) {
  let room = cut(page, boxOf(card));
  for (let n = node; n && n !== card; n = n.parentElement) {
    const style = getComputedStyle(n);
    if (style.overflowX !== "visible" || style.overflowY !== "visible") room = cut(room, boxOf(n));
  }
  return room;
}

// Each line of a node's text as it is drawn, with the room it is drawn in.
function linesOf(node, card) {
  const lines = [];
  const walk = document.createTreeWalker(node, NodeFilter.SHOW_TEXT);
  for (let text = walk.nextNode(); text; text = walk.nextNode()) {
    if (!text.data.trim()) continue;
    const range = document.createRange();
    range.selectNodeContents(text);
    const room = roomOf(text.parentElement, card);
    // A line's box is its em box: its font size tall, at the middle of the line the browser gives, which runs taller
    // by the face's ascent and descent and would meet the line above or below when nothing is drawn there.
    const size = parseFloat(getComputedStyle(text.parentElement).fontSize);
    for (const r of range.getClientRects()) {
      if (r.width <= 0 || r.height <= 0) continue;
      const inset = Math.max(0, (r.height - size) / 2);
      lines.push({ box: { left: r.left, top: r.top + inset, right: r.right, bottom: r.bottom - inset }, room });
    }
  }
  return lines;
}

const visible = (node) => node.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true });

// Why a node is not drawn whole, or null when it is.
function notWhole(node, card) {
  if (!visible(node)) return "it is hidden";
  const lines = linesOf(node, card);
  if (lines.length === 0) return "it draws no text";
  const out = lines.find((line) => !holds(line.room, line.box));
  return out ? `a line at ${say(out.box)} runs out of the box that holds it, ${say(out.room)}` : null;
}

const runsInto = (node, others, card) => {
  const mine = linesOf(node, card).map((l) => l.box);
  for (const [what, other] of others) {
    if (other && linesOf(other, card).some((l) => mine.some((m) => meets(m, l.box)))) return what;
  }
  return null;
};

// The letters and digits of a text.
const letters = (text) => (text.match(/[\p{L}\p{N}]/gu) ?? []).length;

// Whether `shown` is `name` or a cut of it: its pieces, around each ellipsis, are the name's, in order.
function cutOf(shown, name) {
  let from = 0;
  for (const piece of shown.split("…").map((p) => p.trim()).filter(Boolean)) {
    const at = name.indexOf(piece, from);
    if (at < 0) return false;
    from = at + piece.length;
  }
  return true;
}

function ask(value, card) {
  const answers = {};
  const why = {};
  const answer = (id, problem) => {
    answers[id] = problem === undefined ? "-" : problem ? "no" : "yes";
    if (problem) why[id] = problem;
  };
  if (!card) {
    for (const q of questions) answer(q.id, "the page drew no card for it");
    return { answers, why, shown: null };
  }
  const part = (name) => card.querySelector(`[data-part="${name}"]`);
  const model = part("model");
  const percent = part("percent");
  const name = part("name");

  // model
  const label = [value.model, value.effort].filter(Boolean).join(" ");
  if (!model) answer("model", "there is no model");
  else if (norm(model.textContent) !== label) answer("model", `it says "${norm(model.textContent)}", not "${label}"`);
  else {
    const into = runsInto(model, [["the name", name], ["the percent", percent]], card);
    answer("model", notWhole(model, card) ?? (into ? `it runs into ${into}` : null));
  }

  // percent
  if (!value.context) answer("percent");
  else if (!percent) answer("percent", "there is no percent");
  else if (norm(percent.textContent) !== `${value.context.percent}%`) answer("percent", `it says "${norm(percent.textContent)}", not "${value.context.percent}%"`);
  else {
    const into = runsInto(percent, [["the name", name], ["the model", model]], card);
    answer("percent", notWhole(percent, card) ?? (into ? `it runs into ${into}` : null));
  }

  // name
  const shown = name ? norm(name.textContent) : null;
  if (!name) answer("name", "there is no name");
  else if (!cutOf(shown, value.name)) answer("name", `"${shown}" is not "${value.name}" or a cut of it`);
  else if (letters(shown) < Math.min(3, letters(value.name))) answer("name", `"${shown}" keeps fewer than three letters`);
  else answer("name", notWhole(name, card));

  // live
  const units = [...card.querySelectorAll('[data-part="unit"]')];
  const reason = reasons[value.key];
  if ((value.transcript ?? []).length === 0 && !value.failure?.reason && !reason) answer("live");
  else if (units.length === 0) answer("live", "the transcript draws no unit");
  else {
    const uncut = units.filter((u) => !u.hasAttribute("data-cut"));
    const problems = uncut.map((u) => notWhole(u, card));
    const clipped = problems.find(Boolean);
    const cutCount = units.length - uncut.length;
    answer("live", problems.includes(null) ? null : `of its ${units.length} units, ${cutCount} ${cutCount === 1 ? "is" : "are"} cut${clipped ? `, and one is not drawn whole: ${clipped}` : ""}`);
  }

  // Branch
  const family = part("family");
  if (!value.family) {
    answer("branchSeen");
    answer("branchInside");
    answer("branchClear");
  } else if (!family) {
    for (const id of ["branchSeen", "branchInside", "branchClear"]) answer(id, "the card draws no Branch");
  } else {
    const room = roomOf(family.parentElement, card);
    const box = boxOf(family);
    const lines = linesOf(family, card);
    const marks = [...family.querySelectorAll("svg")].map((svg) => ({ box: boxOf(svg), room: roomOf(svg.parentElement, card) }));
    const drawn = [...lines, ...marks];
    const seen = visible(family) && meets(room, box) && drawn.some((d) => meets(d.room, d.box));
    answer("branchSeen", seen ? null : "nothing of it is drawn inside the card");
    const out = !holds(room, box) ? { box, room } : drawn.find((d) => !holds(d.room, d.box));
    answer("branchInside", out ? `a part at ${say(out.box)} runs out of the box that holds it, ${say(out.room)}` : null);
    const hidden = cut(room, box);
    const over = units.flatMap((u) => linesOf(u, card)).find((l) => meets(cut(l.room, l.box), hidden));
    answer("branchClear", over ? `a transcript line at ${say(over.box)} is under Branch, ${say(hidden)}` : null);
  }

  // failed
  if (value.state !== "failed") answer("failed");
  else {
    const failures = [...card.querySelectorAll('[data-part="failure"]')];
    const word = failures.find((f) => norm(f.textContent) === "Failed");
    const told = reason && failures.find((f) => norm(f.textContent) === norm(reason));
    const shortened = reason && !told && failures.find((f) => f !== word && f.textContent.includes("…") && cutOf(norm(f.textContent), norm(reason)));
    const cutUnit = told?.closest('[data-part="unit"]')?.hasAttribute("data-cut");
    if (!word) answer("failed", "it does not say Failed");
    else if (notWhole(word, card)) answer("failed", `Failed: ${notWhole(word, card)}`);
    else if (shortened) answer("failed", `its reason is cut to "${norm(shortened.textContent)}"`);
    else if (reason && !told) answer("failed", `it does not say the reason "${reason}"`);
    else if (cutUnit) answer("failed", "its reason is cut");
    else answer("failed", told ? (notWhole(told, card) ? `the reason: ${notWhole(told, card)}` : null) : null);
  }
  return { answers, why, shown };
}

const drawn = new Map([...document.querySelectorAll("[data-card]")].map((node) => [node.dataset.card, node]));
return {
  questions,
  cards: cards.cards.map((value) => {
    const card = drawn.get(value.key);
    return { key: value.key, name: value.name, state: value.state, ...ask(value, card) };
  }),
};
