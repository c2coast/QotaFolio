// Branch: an agent's own agents, at the foot of its card, drawn as a terminal draws a tree. A rail runs down from the
// family's line and out to each agent; an agent's own agents hang one step further in. Four forms, richest first:
// L, a row for each agent with its newest line and its own agents; M, a row for each agent; S, one line of agents;
// XS, a mark and a count. The family takes the richest form that leaves the transcript its lines and at most a little
// over half the body. Kit has already said the names short, the label once, and the finished agents as a count.
// The plan is pure: `measureOf(font) -> (text) -> width` comes in.
import { el, shape } from "./dom.js";
import { fitEnd, fitMiddle } from "./text/fit.js";
import { branch, grid } from "./tokens.js";
import { planAction } from "./transcript.js";

const labelOf = (who) => (who.effort ? `${who.model} ${who.effort}` : who.model);
const plural = (n, word) => `${n} ${word}${n === 1 ? "" : "s"}`;
const readingOf = (member) => member.failure?.word ?? (member.context ? `${member.context.percent}%` : "–");
const PAIR_GAP = 7; // between a reading and its name, as the head's line and percent
const WIDE = 380; // from this width an agent's newest line sits on its own row's right
const formGap = (form) => (form === "S" || form === "XS" ? 3 : 6);

// An agent's newest line, cut at its end. A failed agent's is its failure.
function liveOf(member, width, { z, fonts, measureOf }) {
  if (width <= 0) return null;
  const caption = measureOf(fonts.caption);
  if (member.failure) {
    const word = member.failure.word;
    const reason = member.failure.reason ? fitEnd(member.failure.reason, width - measureOf(fonts.branchBold)(`${word} `), caption) : "";
    return { kind: "failure", word, text: reason };
  }
  const unit = member.newest;
  if (!unit) return null;
  if (unit.kind === "action") return { kind: "action", ...planAction(unit, width, measureOf(fonts.branch), z.ks - 0.5) };
  const text = unit.kind === "prose" ? unit.sentences?.[unit.sentences.length - 1] ?? "" : unit.text;
  return { kind: "prose", text: fitEnd(text, width, caption) };
}

// The row of one agent: its reading, its name cut to what is left, its own label when not the family's, and the count of
// its own agents where they are not drawn. `inline` puts its newest line on the row's right.
function agentRow(member, depth, { form, width, inline }, ctx) {
  const plain = ctx.measureOf(ctx.fonts.branch);
  const bold = ctx.measureOf(ctx.fonts.branchBold);
  const indent = depth === 0 ? branch.indent : branch.indentDeep;
  const reading = readingOf(member);
  const own = member.model ? labelOf(member) : null;
  const kin = member.family ? member.family.agents.length + member.family.finished : 0;
  // Its own agents are counted where they are not drawn: in M, below the second level, and when all have finished.
  const kids = kin > 0 && (form !== "L" || depth > 0 || member.family.agents.length === 0) ? `+${kin}` : null;
  const fixed = indent + bold(member.failure ? reading : "100%") + PAIR_GAP + (own ? bold(own) + PAIR_GAP : 0) + (kids ? plain(kids) + PAIR_GAP : 0);
  const room = width - fixed;
  let name;
  let live = null;
  if (inline) {
    name = fitMiddle(member.name, Math.min(room, Math.max(90, Math.min(plain(member.name), room * 0.42))), plain);
    const left = room - plain(name) - 14;
    if (left > 60) live = liveOf(member, left, ctx);
  } else {
    name = room < 14 ? "" : fitMiddle(member.name, room, plain);
  }
  return { type: "agent", depth, key: member.key, reading, bad: Boolean(member.failure), band: member.failure ? null : member.context?.band, name, rightToLeft: member.rightToLeft, own, kids, live };
}

// L and M: the family's line, a row for each agent, and a last row for the rest and the finished.
function planTree(form, family, width, cap, ctx) {
  const rowHeight = ctx.z.kl;
  const agents = family.agents;
  const root = { type: "root", count: plural(agents.length + family.finished, "agent"), label: labelOf(family) };
  if (agents.length === 0) return { ok: true, height: 2 * rowHeight, shown: 0, rows: [root, { type: "tail", more: 0, done: family.finished, last: true }] };
  const maxRows = Math.floor(cap / rowHeight) - 1;
  const wide = width >= WIDE;
  const rows = [];
  let shown = 0;
  for (let i = 0; i < agents.length; i++) {
    const member = agents[i];
    const add = [agentRow(member, 0, { form, width, inline: wide }, ctx)];
    if (form === "L" && !wide) {
      const live = liveOf(member, width - branch.indent - ctx.measureOf(ctx.fonts.branchBold)("100%") - PAIR_GAP, ctx);
      if (live) add.push({ type: "live", live });
    }
    if (form === "L" && member.family) for (const kid of member.family.agents) add.push(agentRow(kid, 1, { form, width, inline: false }, ctx));
    const after = agents.length - i - 1;
    // The rest and the finished share the last row.
    if (rows.length + add.length + (family.finished || after ? 1 : 0) > maxRows) break;
    rows.push(...add);
    shown += 1;
  }
  if (shown < 1) return { ok: false, height: Infinity, shown: 0, rows: [] };
  const more = agents.length - shown;
  const tail = more || family.finished ? [{ type: "tail", more, done: family.finished }] : [];
  // The rail ends at the last agent's row; a row under it draws none of the outer rail.
  const tops = rows.map((row, i) => (row.type === "agent" && row.depth === 0 ? i : -1)).filter((i) => i >= 0);
  const lastTop = tail.length ? -1 : tops[tops.length - 1];
  rows.forEach((row, i) => {
    row.below = lastTop >= 0 && i > lastTop;
    if (row.type === "agent" && row.depth === 0) row.last = i === lastTop;
    if (row.type === "agent" && row.depth === 1) row.last = !(rows[i + 1]?.type === "agent" && rows[i + 1].depth === 1);
  });
  const height = (1 + rows.length + tail.length) * rowHeight;
  return { ok: more === 0 || shown >= (form === "L" ? 4 : 3), height, shown, rows: [root, ...rows, ...tail] };
}

// S: one line, each agent its reading and its name, then the rest as `+n`, the finished, and the shared label.
// When the line is too long, the finished count gives way first, then the label, to keep an agent on it.
function planLine(family, width, ctx) {
  const plain = ctx.measureOf(ctx.fonts.branch);
  const bold = ctx.measureOf(ctx.fonts.branchBold);
  const items = family.agents.map((member) => {
    const reading = readingOf(member);
    const name = fitMiddle(member.name, Math.min(100, width * 0.4), plain);
    const own = member.model ? labelOf(member) : null;
    return { reading, bad: Boolean(member.failure), name, own, width: plain(`${reading} ${name}`) + (own ? bold(own) + 6 : 0) + 14 };
  });
  const tails = [];
  if (family.finished) tails.push({ done: family.finished, width: plain(`✓ ${family.finished}`) + 10 });
  const label = labelOf(family);
  if (bold(label) + 100 < width) tails.push({ label, width: bold(label) + 8 });
  const room = width - branch.iconWidth - 8;
  let fit = fitItems(items, room, tails, plain);
  for (let k = 1; fit.shown === 0 && items.length > 0 && k <= tails.length; k++) fit = fitItems(items, room, tails.slice(k), plain);
  return { ok: true, height: ctx.z.kl, shown: fit.shown, rows: [{ type: "line", count: family.agents.length + family.finished, items: items.slice(0, fit.shown), more: items.length - fit.shown, tails: fit.tails }] };
}

function fitItems(items, room, tails, measure) {
  let used = tails.reduce((sum, tail) => sum + tail.width, 0);
  for (let i = 0; i < items.length; i++) {
    const rest = items.length - i - 1;
    const more = rest ? measure(`+${rest}`) + 12 : 0;
    if (used + items[i].width + more > room) return { shown: i, tails };
    used += items[i].width;
  }
  return { shown: items.length, tails };
}

// XS: the mark and the count of agents at work, or of those finished when none is.
function planMark(family, ctx) {
  const text = family.agents.length ? String(family.agents.length) : `✓${family.finished}`;
  return { ok: true, height: branch.iconHeight, width: branch.iconWidth + 4 + ctx.measureOf(ctx.fonts.branchBold)(text) + 2, shown: 0, rows: [{ type: "mark", count: family.agents.length + family.finished, text }] };
}

// The form and rows of a family at the foot of a body `bodyHeight` tall and `width` wide.
export function planFamily(family, ctx) {
  const { z, width, bodyHeight, readingWidth } = ctx;
  const lines = Math.floor(bodyHeight / z.sl);
  const keep = lines >= 8 ? 3 : lines >= 3 ? 2 : 1; // the transcript's lines the family leaves
  for (const form of ["L", "M", "S"]) {
    const cap = Math.min(Math.round(bodyHeight * grid.familyShare), bodyHeight - keep * z.sl - formGap(form));
    if (cap <= 0) continue;
    const plan = form === "S" ? planLine(family, width, ctx) : planTree(form, family, width, cap, ctx);
    if (plan.ok && plan.height <= cap) return { form, gap: formGap(form), inline: false, ...plan };
  }
  // A wide card has room beside the transcript's reading width: the one line sits there, in the bottom-right corner.
  const side = width - readingWidth - 14;
  if (side >= 150) {
    const plan = planLine(family, side, ctx);
    if (plan.shown >= Math.min(1, family.agents.length)) return { form: "S", gap: 0, inline: true, ...plan, width: side };
  }
  // The mark takes a short row of its own only where that costs the transcript no line; else it rides the last line.
  const mark = planMark(family, ctx);
  const gap = formGap("XS");
  const keepsLines = Math.floor((bodyHeight - mark.height - gap) / z.sl) >= lines;
  const inline = bodyHeight - keep * z.sl - gap < mark.height || !keepsLines;
  return { form: "XS", gap, inline, ...mark };
}

// The family's mark: one node at the left and a branch out to each agent, three at most.
function icon(count) {
  const branches = Math.max(1, Math.min(3, count));
  const ys = branches === 1 ? [5.5] : branches === 2 ? [2.5, 8.5] : [1.5, 5.5, 9.5];
  const d = ys.map((y) => `M2.5 5.5C6.5 5.5 6.5 ${y} 10.5 ${y}`).join(" ");
  return shape("svg", { class: "icon", width: branch.iconWidth, height: branch.iconHeight, viewBox: `0 0 ${branch.iconWidth} ${branch.iconHeight}`, "aria-hidden": "true" }, [
    shape("path", { d }),
    shape("circle", { cx: 2.5, cy: 5.5, r: 1.9 }),
    ...ys.map((y) => shape("circle", { cx: 11.6, cy: y, r: 1.5 })),
  ]);
}

const readingNode = (row) => el("span", { classes: ["reading", ...(row.bad ? ["bad"] : [])], text: row.bad ? row.reading : row.reading.padStart(3, " ") });

function liveNode(live, inline) {
  const classes = ["live", ...(inline ? ["inline"] : [])];
  if (live.kind === "failure") return el("span", { classes }, [el("b", { classes: ["bad"], text: live.word }), ` ${live.text}`]);
  if (live.kind === "action") {
    const parts = [el("span", { classes: ["verb"], text: live.verb })];
    if (live.object) parts.push(el("span", { classes: ["object"], text: live.object }));
    if (live.result) parts.push(el("span", { classes: ["result", ...(live.failed ? ["bad"] : [])], text: live.result }));
    if (live.count) parts.push(el("span", { classes: ["count"], text: live.count }));
    return el("span", { classes: [...classes, "act"] }, parts);
  }
  return el("span", { classes, attrs: { dir: "auto" }, text: live.text });
}

function rowNode(row) {
  if (row.type === "root") return el("div", { classes: ["br", "root"] }, [`${row.count} · `, el("b", { text: row.label })]);
  if (row.type === "tail") {
    const parts = [];
    if (row.more) parts.push(el("span", { classes: ["more"], text: `+${row.more} more` }));
    if (row.more && row.done) parts.push(el("span", { classes: ["sep"], text: "·" }));
    if (row.done) parts.push(el("span", { text: `✓ ${row.done} done` }));
    return el("div", { classes: ["br", "last", "done"] }, parts);
  }
  if (row.type === "live") return el("div", { classes: ["br", "cont", ...(row.below ? ["end"] : [])] }, [liveNode(row.live, false)]);
  const classes = ["br", `d${row.depth}`, ...(row.last ? ["last"] : []), ...(row.below ? ["end"] : [])];
  const attrs = row.bad ? { "data-band": "nearlyGone" } : row.band ? { "data-band": row.band } : {};
  const parts = [readingNode(row), el("span", { classes: ["who"], attrs: { dir: row.rightToLeft ? "rtl" : "ltr" }, text: row.name })];
  if (row.kids) parts.push(el("span", { classes: ["kids"], text: row.kids }));
  if (row.own) parts.push(el("span", { classes: ["own"], text: row.own }));
  if (row.live) parts.push(liveNode(row.live, true));
  return el("div", { classes, attrs }, parts);
}

function lineNode(row) {
  const parts = [icon(row.count)];
  for (const item of row.items) {
    const bits = [el("span", { classes: ["reading", ...(item.bad ? ["bad"] : [])], text: item.reading }), el("span", { classes: ["who"], text: item.name })];
    if (item.own) bits.push(el("span", { classes: ["own"], text: item.own }));
    parts.push(el("span", { classes: ["item"] }, bits));
  }
  if (row.more) parts.push(el("span", { classes: ["item", "more"], text: `+${row.more}` }));
  for (const tail of row.tails) parts.push(tail.done ? el("span", { classes: ["finished"], text: `✓ ${tail.done}` }) : el("span", { classes: ["shared"], text: tail.label }));
  return el("div", { classes: ["br", "one"] }, parts);
}

// The nodes of a planned family.
export function drawFamily(plan) {
  const classes = ["family", plan.form, ...(plan.inline ? ["inline"] : [])];
  const vars = plan.inline ? { "--family-width": `${plan.width}px` } : { "--family-height": `${plan.height}px`, "--family-gap": `${plan.gap}px` };
  const attrs = { "data-part": "family", "data-form": plan.form };
  if (plan.form === "XS") {
    const [row] = plan.rows;
    return el("div", { classes, attrs, vars }, [el("span", { classes: ["mark"], attrs: { title: plural(row.count, "agent") } }, [icon(row.count), el("span", { text: row.text })])]);
  }
  if (plan.form === "S") return el("div", { classes, attrs, vars }, [lineNode(plan.rows[0])]);
  return el("div", { classes, attrs, vars }, plan.rows.map(rowNode));
}
