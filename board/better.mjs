/**
 * Picks out of `better.json`, the book of better ways, those that one drawing (SHAPES.md, section 3) calls for, each with where
 * it was seen. A way whose sign stands in the drawing's own fields has a test here under its id, and the test gives the ids it
 * was seen at. A way with no test needs eyes, and is the expert's to hold against the work.
 *
 * Nothing here is advice yet. The book says what was measured elsewhere, and the expert looks whether it holds in this work.
 */
import { host } from './host.mjs'
import { order } from './order.mjs'
import { weave } from './look.mjs'

const BOOK = JSON.parse(host.own('better.json'))
const HIGH = ['high', 'xhigh', 'max'], TOP = ['xhigh', 'max'], STRONG = /opus|fable/i, LIST = /\.(csv|tsv|jsonl?|xlsx|parquet)$/i
const n = j => j?.times?.n ?? 1, ids = xs => xs.map(x => x.id)

/** The drawing as the tests ask about it. `agents` are the lines of the crew that are neither a program nor this conversation. */
function ask(drawing) {
  const w = weave(drawing), crew = drawing.crew ?? [], jobsOf = c => (c.jobs ?? []).map(j => w.jobs.get(j)).filter(Boolean), count = c => c.count ?? 1
  const stepsEach = c => jobsOf(c).reduce((s, j) => s + (j.steps ?? 0) * n(j), 0) / count(c), does = (c, kind) => jobsOf(c).some(j => j.kind === kind)
  const agents = crew.filter(c => !['program', 'session'].includes(c.by)), checks = w.J.filter(j => j.kind === 'check'), makes = w.J.filter(j => ['make', 'redo'].includes(j.kind))
  const over = c => [...new Set([...(c.for ?? []), ...(c.needs ?? [])])].filter(id => w.jobs.has(id) && w.jobs.get(id).kind !== 'check')
  const follows = (a, b, seen = new Set()) => (a.after ?? []).some(id => id === b.id || (!seen.has(id) && seen.add(id) && crew.some(c => c.id === id && follows(c, b, seen))))
  const pairs = crew.flatMap((a, i) => crew.slice(i + 1).map(b => [a, b])), apart = ([a, b]) => !follows(a, b) && !follows(b, a)
  const carried = new Map(); for (const c of agents) for (const p of new Set([...(c.carries ?? []), ...jobsOf(c).flatMap(j => j.reads ?? [])])) carried.set(p, [...(carried.get(p) ?? []), c])
  const settled = id => w.open.get(id)?.settledBy ?? id, files = order(w.J.map(j => ({ ...j, needs: (j.needs ?? []).map(settled) })))
  return { ...w, files, crew, agents, checks, makes, jobsOf, count, stepsEach, does, over, pairs, apart, carried }
}

const TESTS = {
  'settle-first': a => ids(a.open_.filter(o => !o.settledBy && a.after(o.id).length)),
  'full-spec': a => ids(a.ends_.filter(e => !e.known)),
  'ask-once-before': a => a.open_.filter(o => !o.settledBy).length >= 2 ? ids(a.open_.filter(o => !o.settledBy)) : [],
  'proof-first': a => ids(a.ends_.filter(e => { const by = a.makes.filter(m => (m.for ?? []).includes(e.id)); return e.known && by.length && !by.some(m => [...a.before(m.id)].some(b => a.jobs.get(b)?.kind === 'check' || /\b(test|proof|check)/i.test(a.jobs.get(b)?.does ?? ''))) })),
  'read-once': a => [...a.carried].filter(([, cs]) => cs.reduce((s, c) => s + a.count(c), 0) >= 3).slice(0, 8).map(([p, cs]) => `${p.split('/').slice(-3).join('/')} (${ids(cs).join(', ')})`),
  'program-does-it': a => ids(a.J.filter(j => j.exact && (a.seats.get(j.id) ?? [{}]).some(c => c.by !== 'program'))),
  'repeat-becomes-a-script': a => ids(a.J.filter(j => j.kind !== 'check' && n(j) >= 12)),
  'fix-at-the-source': a => ids(a.J.filter(j => j.kind === 'redo')),
  'table-as-file': a => a.agents.filter(c => (c.carries ?? []).some(p => LIST.test(p))).map(c => c.id),
  'one-check-at-the-end': a => a.checks.length >= 3 && a.checks.length >= a.makes.length ? ids(a.checks) : [],
  'first-of-many': a => ids(a.makes.filter(m => m.kind === 'make' && n(m) >= 4)),
  'run-the-failures-again': a => ids(a.agents.filter(c => HIGH.includes(c.effort) && a.jobsOf(c).some(j => j.kind === 'make' && n(j) >= 4))),
  'one-critic': a => ids(a.ends_.filter(e => a.makes.some(m => (m.for ?? []).includes(e.id)) && !a.checks.some(c => [...(c.for ?? []), ...a.before(c.id)].some(x => x === e.id || (a.jobs.get(x)?.for ?? []).includes(e.id))))),
  'cap-the-rounds': a => ids(a.J.filter(j => ['check', 'redo'].includes(j.kind) && j.times?.basis === 'range' && (j.times.high ?? 0) > 3)),
  'check-to-stake': a => ids(a.checks.filter(c => n(c) >= 6)),
  'finding-needs-its-redo': a => ids(a.checks.filter(c => !a.J.some(j => j.kind === 'redo' && [...a.before(j.id)].includes(c.id)))),
  'no-check-of-a-check': a => ids(a.checks.filter(c => (c.for ?? []).some(x => a.jobs.get(x)?.kind === 'check'))),
  'one-agent-for-a-chain': a => a.pairs.filter(([x, y]) => !a.apart([x, y]) && a.count(x) === 1 && a.count(y) === 1 && [x, y].every(c => a.agents.includes(c) && a.stepsEach(c) < 40 && !a.does(c, 'check')) && (x.carries ?? []).some(p => (y.carries ?? []).includes(p))).map(ids).map(p => p.join('+')),
  'batch-the-small': a => ids(a.agents.filter(c => a.count(c) >= 4 && a.stepsEach(c) <= 8)),
  'not-too-many-in-one': a => a.crew.filter(c => c.by !== 'program' && a.jobsOf(c).some(j => n(j) / a.count(c) >= 15)).map(c => c.id),
  'divide-by-context': a => a.pairs.filter(([x, y]) => { const [p, q] = [x.carries ?? [], y.carries ?? []]; return p.length >= 3 && q.length >= 3 && p.filter(f => q.includes(f)).length >= .7 * Math.min(p.length, q.length) }).map(ids).map(p => p.join('+')),
  'lean-start': a => ids(a.agents.filter(c => a.count(c) >= 4 && a.stepsEach(c) <= 15 && !/explore/i.test(c.type ?? ''))),
  'cheap-for-looking': a => ids(a.agents.filter(c => STRONG.test(c.model ?? '') && a.jobsOf(c).length && a.jobsOf(c).every(j => j.kind === 'find'))),
  'effort-by-edges': a => a.agents.length >= 3 && new Set(a.agents.map(c => c.effort)).size === 1 && HIGH.includes(a.agents[0].effort) ? ids(a.agents) : [],
  'say-when-done': a => ids(a.agents.filter(c => TOP.includes(c.effort) && a.does(c, 'make'))),
  'when-a-helper-pays': a => ids(a.agents.filter(c => a.count(c) === 1 && a.jobsOf(c).length && a.jobsOf(c).every(j => j.kind === 'find'))),
  'light-lead': a => a.agents.reduce((s, c) => s + a.count(c), 0) >= 8 ? ids(a.agents) : [],
  'give-the-known-facts': a => { const c = a.agents.filter(c => a.does(c, 'make') || a.does(c, 'check')); return c.reduce((s, x) => s + a.count(x), 0) >= 4 ? ids(c) : [] },
  'no-step-for-good-measure': a => ids(a.J.filter(j => !j.from && !['redo', 'close', 'check'].includes(j.kind) && !(j.for ?? []).length)),
  'few-at-once': a => { const makers = a.agents.filter(c => a.does(c, 'make')); return [...a.files.hands.map(h => `${h.jobs.join('+')} (${h.files.slice(0, 3).join(', ')})`), ...ids(makers.filter(c => a.count(c) + makers.filter(d => d !== c && a.apart([c, d])).reduce((s, d) => s + a.count(d), 0) > 3))] },
  'order-the-files-prove': a => [...a.files.hidden, ...a.files.backward].map(h => `${h.job} uses ${h.uses.slice(0, 2).join(', ')} of ${h.of}`),
  'a-list-of-files-is-short': a => { const makers = a.agents.filter(c => a.does(c, 'make')); return ids(makers.filter(c => a.count(c) > 1 || makers.some(d => d !== c && a.apart([c, d])))) },
  'open-the-loop': a => a.files.loops.map(l => `${l.jobs.join('+')}, opened best by ${l.tear.job} without ${l.tear.without}`),
  'helpers-from-twenty': a => ids(a.agents.filter(c => a.count(c) >= 3 && a.jobsOf(c).some(j => j.kind === 'make' && n(j) >= 3 && n(j) < 20)))
}

/** The ways a drawing calls for, each with where (`at`). */
export function better(drawing, book = BOOK) {
  const a = ask(drawing)
  return book.map(way => ({ ...way, at: TESTS[way.id]?.(a) ?? [] })).filter(way => way.at.length)
}

/** The ways, to read. */
export const page = ways => [`${ways.length} ways measured elsewhere whose sign stands in this drawing. Each holds here only if you look and it does.`, '', ...ways.map(w => `- **${w.id}**, at ${w.at.slice(0, 6).join(', ')}${w.at.length > 6 ? ` and ${w.at.length - 6} more` : ''}. ${w.do} It gave: ${w.gives} Keeps: ${w.keeps}`)].join('\n')

/** What else would do it, asked of each kind of job that takes a twentieth of the work or more, the largest first. */
export function instead(d, price) {
  const { look, kinds } = JSON.parse(host.own('instead.json')), units = j => price.jobs[j.id]?.units ?? 0, all = d.jobs.reduce((s, j) => s + units(j), 0)
  const rows = Object.keys(kinds).map(kind => { const js = d.jobs.filter(j => j.kind === kind).sort((a, b) => units(b) - units(a)); return { kind, js, share: js.reduce((s, j) => s + units(j), 0) / all } }).filter(r => r.share >= .05).sort((a, b) => b.share - a.share)
  return ['## What else would do it', '', look, '', ...rows.map(({ kind, js, share }) => `- **${kind}, ${Math.round(100 * share)}%** (${js.slice(0, 4).map(j => j.id).join(', ')}${js.length > 4 ? ` and ${js.length - 4} more` : ''}). ${kinds[kind].ask} The cheapest that does the whole of it: ${kinds[kind].ways.join('; ')}.`)].join('\n')
}
