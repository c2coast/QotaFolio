// One card: the plan of its parts for its size, and its nodes.
// The head is Gauge at every size. Row one holds the name, in the smaller face and not bold, and the model and effort in
// bold beside it. Row two holds the level line with the context percent at its end. Where the name would keep fewer than
// about ten letters beside the model, the model moves down to start row two (`gauge2`). Where even that leaves the line
// no room between the model and the percent, the line runs under the head, the full width, and the model and the percent
// share row two (`gauge3`). Where the model and the percent do not fit one row, the percent joins the name on row one, the
// line runs under them, and the model and effort take a row alone, whole, wrapping at their space if they must (`gauge4`).
// The body below is the transcript, centred in its space, with
// the card's own agents, Branch, at its foot.
// The plan is pure: `measureOf(font) -> (text) -> width` comes in, so a test can give every letter one width.
import { el } from "./dom.js";
import { drawFamily, planFamily } from "./family.js";
import { lineCount } from "./text/fit.js";
import { cutName } from "./text/names.js";
import { grid, levelLine, scale, type } from "./tokens.js";
import { drawTranscript, planTranscript } from "./transcript.js";

// The scales, tallest first. A card takes the first whose height it reaches; `micro` is the last resort.
const SCALES = ["roomy", "regular", "small", "tiny"];
export const scaleFor = (height) => SCALES.find((name) => height >= scale[name].fromHeight) ?? "tiny";

// Every face a card draws, at one scale.
export const fontsOf = (z) => ({
  name: `${type.regular} ${z.nf}px ${type.sans}`,
  model: `${type.semibold} ${z.mf}px ${type.sans}`,
  percent: `${type.semibold} ${z.pf}px ${type.sans}`,
  prose: `${type.regular} ${z.sf}px ${type.sans}`,
  notice: `${type.regular} ${z.sf - 0.5}px ${type.sans}`,
  action: `${type.regular} ${z.af}px ${type.mono}`,
  caption: `${type.regular} ${z.ks}px ${type.sans}`,
  branch: `${type.regular} ${z.ks - 0.5}px ${type.mono}`,
  branchBold: `${type.semibold} ${z.ks - 0.5}px ${type.mono}`,
});

export const labelOf = (card) => (card.effort ? `${card.model} ${card.effort}` : card.model);
export const percentOf = (context) => (context ? `${context.percent}%` : "–");
// The word a card's state puts in its gauge row: a failure's word, or a tick for an agent that finished.
export const wordOf = (card) => card.failure?.word ?? (card.state === "finished" ? "✓" : null);

const NAME_GAP = 8; // between the name and the model, and the name and the percent
const TEN_LETTERS = "office she…"; // the width under which a name no longer reads beside the model
const FORMS = ["gauge", "gauge2", "gauge3", "gauge4"];

// The head's form and widths at one scale. The form comes from `reference`, the widest label on the Deck, so every card
// of the Deck takes the same form and their rows line up; the widths come from the card's own label and word.
function atScale(name, width, height, { label, reference, percent, word }, measureOf) {
  let z = scale[name];
  const f = fontsOf(z);
  const inner = width - 2 * z.px;
  const model = measureOf(f.model);
  const [labelWidth, referenceWidth] = [model(label), model(reference)];
  const percentWidth = measureOf(f.percent)(percent);
  const wordWidth = word ? model(word) + levelLine.gapShort : 0;
  const rowTwo = (labelSpace) => inner - labelSpace - percentWidth - 2 * levelLine.gapShort - wordWidth;

  let form = "gauge";
  let nameWidth = inner - labelWidth - NAME_GAP;
  let lineWidth = inner - percentWidth - levelLine.gap - wordWidth;
  let labelLines = 1;
  let head = z.ht + z.nl + z.gh;
  if (inner - referenceWidth - NAME_GAP < measureOf(f.name)(TEN_LETTERS)) {
    // The model moves down to start row two, and the name takes row one whole.
    nameWidth = inner;
    if (rowTwo(referenceWidth) >= levelLine.smallestWidthBetween) {
      form = "gauge2";
      lineWidth = rowTwo(labelWidth);
    } else if (rowTwo(referenceWidth) + levelLine.gapShort >= 0) {
      // No room for the line between them: it runs under the head, the full width, the percent above its end.
      form = "gauge3";
      lineWidth = inner;
      head += levelLine.height + 2 * levelLine.gapUnder;
    } else {
      // No room for the model and the percent on one row: the percent joins the name, and the model and effort take a
      // row alone, or wrap at their space onto a second where the card is narrower than they are.
      form = "gauge4";
      nameWidth = inner - percentWidth - NAME_GAP - wordWidth;
      lineWidth = inner;
      labelLines = Math.min(3, lineCount(reference, inner, model));
      head = z.ht + z.nl + levelLine.height + 2 * levelLine.gapUnder + labelLines * z.nl;
    }
  }

  let bodyHeight = height - head - z.bt - z.bb;
  let lines = Math.floor(bodyHeight / z.sl);
  // A small card a few points short of one more live line takes them from its padding: a line read beats a margin.
  const short = z.sl - (bodyHeight - lines * z.sl);
  if (lines >= 1 && lines <= 3 && short <= 5 && z.bt + z.bb - 2 >= short) {
    const top = Math.ceil(short / 2);
    z = { ...z, bt: z.bt - top, bb: z.bb - (short - top) };
    bodyHeight += short;
    lines += 1;
  }
  // How far the head runs past the card's foot, when the card is too short for it.
  const over = Math.max(0, head + z.bb - height);
  return { form, scale: name, z, inner, head, over, nameWidth, lineWidth, labelLines, bodyHeight: Math.max(0, bodyHeight), lines: Math.max(0, lines) };
}

// The plan of a card of this size: its scale, its head's form, the width of its name and its line, and its body.
// `head` is `{ label, reference, percent, word }`: its own label, the widest label on the Deck, the widest percent the
// Deck may show, and the word of its state.
// The card's own scale, unless the last resort gives it a live line it lacks, a head that runs past its foot by less,
// or a plainer head.
export function planCard(width, height, head, measureOf) {
  const said = { reference: head.label, percent: "100%", word: null, ...head };
  const first = atScale(scaleFor(height), width, height, said, measureOf);
  if (first.lines >= 1 && FORMS.indexOf(first.form) < 3) return first;
  const micro = atScale("micro", width, height, said, measureOf);
  const rank = (p) => [p.lines >= 1 ? 0 : 1, p.over, FORMS.indexOf(p.form)];
  const [a, b] = [rank(first), rank(micro)];
  const at = a.findIndex((value, i) => value !== b[i]);
  return at >= 0 && b[at] < a[at] ? micro : first;
}

// What the grid adds to a shape's score for the card that shape gives: a head that had to move its model, the last-resort
// scale, and no live line at all. The label is a long one of Claude's, so a shape is judged by a card that holds it.
export function penaltyOf(measureOf) {
  const cost = { gauge: 0, gauge2: 0.4, gauge3: 0.6, gauge4: 1 };
  return (width, height) => {
    const plan = planCard(width, height, { label: "sonnet medium" }, measureOf);
    return cost[plan.form] + (plan.scale === "micro" ? 1.2 : 0) + (plan.lines < 1 ? 20 : 0);
  };
}

// What every card's head is planned for: the widest label of the cards, at one scale's face, and the widest percent
// they may show, by its count of digits. Two digits at the least, so a percent that passes 9 changes no head.
export function headOf(cards, measureOf) {
  const model = measureOf(fontsOf(scale.regular).model);
  const reference = cards.map(labelOf).reduce((widest, label) => (model(label) > model(widest) ? label : widest), "");
  const digits = Math.max(2, ...cards.map((card) => String(card.context?.percent ?? 0).length));
  return { reference, percent: `${"9".repeat(digits)}%` };
}

// The units a card's transcript draws: Kit's, and a failure's reason as the newest, so it is read first.
function unitsOf(card) {
  if (card.failure?.reason) return [...card.transcript, { kind: "failure", text: card.failure.reason }];
  return card.transcript;
}

const px = (value) => `${value}px`;

// A name's cut depends only on the names on the Deck and the width, which seldom change between pushes, while finding
// it measures every rival's cut. So the cuts are remembered, and forgotten when they pass a few hundred.
const cuts = new Map();
function nameAt(text, rivals, width, font, measureOf) {
  const key = `${width}\n${font}\n${text}\n${rivals.join("\n")}`;
  let cut = cuts.get(key);
  if (cut === undefined) {
    if (cuts.size >= 500) cuts.clear();
    cut = cutName({ text, rivals }, width, measureOf(font));
    cuts.set(key, cut);
  }
  return cut;
}

function level(context, failed) {
  if (!context) return el("div", { classes: ["level", "none"] });
  const fill = context.percent <= 0 ? "0px" : `max(${px(levelLine.smallestFill)}, ${Math.min(100, context.percent)}%)`;
  return el("div", { classes: ["level"], attrs: failed ? {} : { "data-band": context.band }, vars: { "--fill": fill } }, [el("i")]);
}

// The nodes of one card, for its plan. `rivals` are the other cards' names, and `head` is what `headOf` says of the Deck.
export function drawCard(card, { width, height, rivals, head }, measureOf) {
  const label = labelOf(card);
  const word = wordOf(card);
  const plan = planCard(width, height, { label, ...head, word }, measureOf);
  const { z } = plan;
  const f = fontsOf(z);
  const ended = card.state === "failed" || card.state === "stopped";

  const shownName = nameAt(card.name, rivals, plan.nameWidth, f.name, measureOf);
  const name = el("span", { classes: ["name"], attrs: { "data-part": "name", dir: card.rightToLeft ? "rtl" : "ltr", ...(shownName !== card.name ? { title: card.name } : {}) }, text: shownName });
  const model = el("span", { classes: ["model"], attrs: { "data-part": "model" }, text: label });
  const percent = el("span", { classes: ["percent", ...(card.context ? [] : ["none"])], attrs: { "data-part": "percent" }, text: percentOf(card.context) });
  const stateWord = word && el("span", { classes: ["word"], attrs: { "data-word": card.state, ...(card.failure ? { "data-part": "failure" } : {}) }, text: word });
  const line = level(card.context, ended);

  let top;
  if (plan.form === "gauge") top = [el("div", { classes: ["row"] }, [name, model]), el("div", { classes: ["gauge"] }, [stateWord, line, percent].filter(Boolean))];
  else if (plan.form === "gauge2") top = [el("div", { classes: ["row"] }, [name]), el("div", { classes: ["gauge"] }, [model, stateWord, line, percent].filter(Boolean))];
  else if (plan.form === "gauge3") top = [el("div", { classes: ["row"] }, [name]), el("div", { classes: ["gauge"] }, [model, stateWord, el("span", { classes: ["spacer"] }), percent].filter(Boolean)), line];
  else top = [el("div", { classes: ["row"] }, [name, stateWord, percent].filter(Boolean)), line, el("div", { classes: ["label"], vars: { "--label-lines": plan.labelLines } }, [model])];

  // The bottom part first: it takes its room from the foot; the transcript sits in the middle of what is left.
  const readingWidth = Math.round(z.sf * grid.readingWidth);
  const family = card.family ? planFamily(card.family, { z, fonts: f, width: plan.inner, bodyHeight: plan.bodyHeight, readingWidth, measureOf }) : null;
  const beside = family?.inline ? family.width + NAME_GAP : 0;
  const below = family && !family.inline ? family.height + family.gap : 0;
  const transcriptWidth = Math.min(plan.inner - beside, readingWidth);
  const transcriptHeight = Math.max(0, plan.bodyHeight - below);
  const transcript = planTranscript(unitsOf(card), { z, fonts: f, width: transcriptWidth, height: transcriptHeight, measureOf });

  const body = el("div", { classes: ["body"] }, [
    el("div", { classes: ["transcript", ...(family?.inline ? ["low"] : [])], attrs: { "data-part": "transcript" }, vars: { "--tx-height": px(transcriptHeight), "--tx-width": px(transcriptWidth) } }, drawTranscript(transcript)),
    ...(family ? [drawFamily(family)] : []),
  ]);

  const vars = { "--nf": px(z.nf), "--nl": px(z.nl), "--mf": px(z.mf), "--pf": px(z.pf), "--gh": px(z.gh), "--ht": px(z.ht), "--sf": px(z.sf), "--sl": px(z.sl), "--af": px(z.af), "--kl": px(z.kl), "--ks": px(z.ks), "--kb": px(z.ks - 0.5), "--px": px(z.px), "--bt": px(z.bt), "--bb": px(z.bb), "--body": px(plan.bodyHeight), "--ns": px(z.sf - 0.5) };
  const content = el("div", { classes: ["content"], vars }, [el("div", { classes: ["top"] }, top), body]);
  return { content, form: plan.form, scale: plan.scale };
}
