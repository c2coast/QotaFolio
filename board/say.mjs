// Holds the expert's page against what the board printed for him, and says what is not right yet. Each is a sentence he can act
// on, and when there is none the page may go out. What he says in words is his: this looks at his figures, at the ends of the
// work and at what is undecided.
import { misplaced, ofHisOwn, stems } from './backed.mjs'
import { lost, weave } from './look.mjs'

const HANGS = .05   // a question on which less of the work hangs than this does not move the figure
const list = xs => xs.map(x => `- ${x}`).join('\n')

/** Whether a page speaks of this: by its id, or with half of its words in one paragraph or one row of a list. */
const speaksOf = (page, id, text) => {
  const words = [...stems(text)]
  return new RegExp(`\\b${id}\\b`).test(page) || page.split(/\n\s*\n|\n(?=\s*(?:[-*]|\d+\.)\s)/).some(part => { const own = stems(part); return words.length && words.filter(w => own.has(w)).length >= words.length / 2 })
}

/**
 * page: what the expert wrote. `read` is the page the work was read into, `old` what was printed for drawings that have changed
 * since, and each way of `ways`, the first and then the better, is { drawing, text, price }, `text` as it was printed and `price` as it was then.
 */
export function say(page, { read, old, ways }) {
  const printed = [read, ...ways.map(w => w.text)], drawings = ways.map(w => w.drawing), [first, better] = ways, now = better ?? first, out = []
  const bare = ofHisOwn(page, printed), late = bare.filter(f => !ofHisOwn(f.says, old).some(g => g.value === f.value)), own = bare.filter(f => !late.includes(f))
  if (late.length) out.push(`Figures of a drawing that has changed since. Take the one that was printed last:\n${list(late.map(f => f.says))}`)
  if (own.length) out.push(`Figures that no instrument printed. Each is yours: count it, say where it is from, or take it out:\n${list(own.map(f => f.says))}`)
  const other = misplaced(page, printed, drawings)
  if (other.length) out.push(`Shares given to another part than the one they were printed for:\n${list(other)}`)
  const gone = better ? lost(first.drawing, better.drawing).filter(g => !speaksOf(page, g.end.id, g.end.what)) : []
  if (gone.length) out.push(`What the better way no longer gives, and the page does not say so:\n${list(gone.map(g => g.saw))}`)
  const w = weave(now.drawing), share = o => w.after(o.id).reduce((n, j) => n + (now.price.jobs[j]?.units ?? 0), 0) / (now.price.total.likely || 1)
  const open = w.open_.filter(o => !o.settledBy && share(o) >= HANGS && !speaksOf(page, o.id, o.question))
  if (open.length) out.push(`What is undecided and moves the figure, and the page does not name it:\n${list(open.map(o => `${o.id} (${o.question}): ${Math.round(100 * share(o))}% of the work hangs on it.`))}`)
  return out
}
