/**
 * Holds a report against what the instruments printed, and names every figure in it that none of them gave. The expert writes the
 * words and the programs write the figures, and this is how he sees, before he sends it, where he wrote one of his own.
 *
 * It goes through the report one paragraph at a time. A number passes if an instrument printed it, rounded or not, and so does
 * one that two passing numbers of its own paragraph come to when they are added, subtracted or divided, or when one is taken as
 * a share of the other in percent. The idea is OpenTakeoff's; the code is ours.
 */
const SMALL = 10   // up to ten a reader counts for himself on the page, in whole numbers. `0.37 times` is a figure like any other
const SCALE = { thousand: 1e3, k: 1e3, million: 1e6, m: 1e6 }
/** What only looks like a figure: a place in a file, a name with a digit in it, a date, a version, an address. */
const NAMES = /https?:\/\/\S+|`[^`]*`|\S*:\d+(?:[-,]\d+)*|\b\d{4}-\d\d-\d\d\b|\b\d+\.\d+\.\d+\b|\b(?:Fable|Opus|Sonnet|Haiku) \d+(?:\.\d+)?\b|\b[A-Za-z][\w/.-]*\d[\w/.-]*|^\s*\d+[.)]\s/gm

/** Reads the numbers out of a text, each with its words around it and how finely it was written. */
export function numbersIn(text) {
  const plain = text.replace(NAMES, m => ' '.repeat(m.length))
  return [...plain.matchAll(/(\d[\d,]*(?:\.\d+)?)(?:\s?(thousand|million|[kKM])\b)?/g)].map(m => {
    const digits = m[1].replace(/,/g, ''), scale = SCALE[m[2]?.toLowerCase()] ?? 1, decimals = digits.split('.')[1]?.length ?? 0, zeros = decimals ? 0 : /0*$/.exec(digits)[0].length
    return { value: Number(digits) * scale, grain: scale * (decimals ? 10 ** -decimals : 10 ** Math.min(zeros, digits.length - 1)), says: text.slice(Math.max(0, m.index - 40), m.index + m[0].length + 25).replace(/\s+/g, ' ').trim() }
  })
}

/** The numbers the expert wrote himself: no instrument printed them, and no two of their paragraph come to them. */
export function ofHisOwn(report, printed) {
  const known = printed.flatMap(numbersIn).map(f => f.value), near = (f, x) => Math.abs(f.value - x) <= f.grain / 2 + 1e-9
  return report.split(/\n\s*\n/).flatMap(part => {
    const here = numbersIn(part), backed = here.filter(f => f.value <= SMALL && Number.isInteger(f.value) || known.some(x => near(f, x) || near(f, 100 * x)))
    const made = backed.flatMap(({ value: a }) => backed.flatMap(({ value: b }) => a === b ? [] : [a + b, a - b, a / b, 100 * a / b, 100 - 100 * a / b]))
    return here.filter(f => !backed.includes(f) && !made.some(x => near(f, x)))
  })
}

const COMMON = new Set('about after agent agents again another before below between case cases each every first from hold holds into itself largest least more most only other over parts same share takes than that their then there these they this those three what when where which whole with work works would your'.split(' '))
export const stems = t => new Set((String(t).toLowerCase().match(/[a-z]{4,}|\b\d\d\b/g) ?? []).filter(w => !COMMON.has(w)).map(w => w.slice(0, 5)))

/** The shares an instrument printed, each with the line or the job it was printed for, in the drawing's own words. */
function rows(printed, drawings) {
  const does = new Map(drawings.flatMap(d => (d.jobs ?? []).map(j => [j.id, j.does ?? '']))), out = []
  for (const line of printed.flatMap(t => t.split('\n'))) {
    const crew = /^- \*\*(C\d+), (\d+(?:\.\d+)?)%\*\*: (.*)/.exec(line), job = /^\| (J\d+) \| (\d+(?:\.\d+)?)% \|(.*)\|/.exec(line), [, id, share, rest] = crew ?? job ?? []
    if (!id) continue
    const text = crew ? `${/the lead itself/.test(rest) ? 'your own seat, the lead, session, conversation. ' : ''}${(rest.split('.')[0].match(/J\d+/g) ?? []).map(j => does.get(j) ?? '').join('; ')}` : rest.split('|').pop().trim()
    out.push({ id, share: Number(share), text, stems: stems(text) })
  }
  return out
}

/** Shares that were printed for another part than the one the report gives them to. Silent where the report's words name no part. */
export function misplaced(report, printed, drawings) {
  const all = rows(printed, drawings), weight = new Map(), weeks = printed.flatMap(t => t.split('\n')).filter(l => /of a week/.test(l)).flatMap(l => [...l.matchAll(/(\d+(?:\.\d+)?)%/g)].map(m => Number(m[1])))
  for (const r of all) for (const w of r.stems) weight.set(w, new Set([...(weight.get(w) ?? []), r.text]))
  const like = (words, r) => [...words].reduce((n, w) => n + (r.stems.has(w) ? 1 / weight.get(w).size : 0), 0), out = []
  for (const sentence of report.replace(NAMES, m => ' '.repeat(m.length)).split(/\n|(?<=[.;])\s/)) {
    let from = 0
    for (const m of sentence.matchAll(/(\d+(?:\.\d+)?)\s?(?:%| in 100)/g)) {
      const words = stems(sentence.slice(from, m.index)), grain = 10 ** -(m[1].split('.')[1]?.length ?? 0), mine = all.filter(r => Math.abs(r.share - Number(m[1])) <= grain / 2 + 1e-9); from = m.index + m[0].length
      if (/\bweek\b/.test(sentence) && weeks.length && (/^ (of (?:an? |[^.,;%]{1,40}['’]s )[^.,;]*week|to \d|and \d)/.test(sentence.slice(from)) || /\d% (to|and) $/.test(sentence.slice(0, m.index)))) { if (!weeks.some(x => Math.abs(x - Number(m[1])) <= grain / 2 + 1e-9)) out.push(`${m[0]} stands where a share of a week is said ("${sentence.slice(Math.max(0, m.index - 60), from).trim()}"), and no instrument printed it for a week.`); continue }
      const best = all.map(r => ({ r, n: like(words, r) })).sort((a, b) => b.n - a.n)[0]
      if (!mine.length || mine.some(r => like(words, r) > best.n / 3)) continue
      if (best.n >= .5) out.push(`${m[0]} was printed for ${mine[0].id} (${mine[0].text.slice(0, 90)}), and "${sentence.slice(Math.max(0, m.index - 60), m.index).trim()}" reads like ${best.r.id} (${best.r.text.slice(0, 90)}), which was printed with ${best.r.share}%.`)
    }
  }
  return out
}
