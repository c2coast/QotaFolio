// Looks over a drawing and says what it sees: findings (SHAPES.md, section 4). A finding is a fact about the drawing with
// where it can be seen, and never advice, because what a part is for is known to the planner and not to a program.
// Ten machines, each a function from the drawing to findings. They read no file: what is on the disk is in the intake.
import { order } from './order.mjs'
import { PER_CHAR } from './tokens.mjs'

const pathsMeet = (a, b) => {
  const plain = s => s.replace(/\/?\*.*$/, '').replace(/:\d+(-\d+)?$/, '').replace(/\/$/, '')
  const [x, y] = [plain(a), plain(b)]
  if (!x || !y) return false
  return x === y || x.startsWith(y + '/') || y.startsWith(x + '/') || (x.includes('/') && (x.endsWith('/' + y) || y.endsWith('/' + x)))
}
const list = (xs, most = 4) => xs.length <= most ? xs.join(', ') : `${xs.slice(0, most).join(', ')} and ${xs.length - most} more`
const many = (n, one, more = one + 's') => `${n} ${n === 1 ? one : more}`
const EFFORTS = ['low', 'medium', 'high', 'xhigh', 'max']
const times = j => j.times?.n ?? 1
const words = s => new Set(String(s).toLowerCase().match(/[a-z][a-z-]{3,}/g) ?? [])
const alike = (a, b) => { const x = words(a), y = words(b); let n = 0; for (const w of x) if (y.has(w)) n++; return n / Math.max(1, Math.min(x.size, y.size)) }

/** The drawing with its links worked out once: who needs whom, all the way down, and who does what. */
export function weave(d) {
  const jobs = new Map((d.jobs ?? []).map(j => [j.id, j])), ends = new Map((d.ends ?? []).map(e => [e.id, e])), open = new Map((d.open ?? []).map(o => [o.id, o]))
  const settles = new Map((d.open ?? []).filter(o => o.settledBy).map(o => [o.settledBy, o.id]))
  // What a job waits for: what it says it needs, and the job that settles a question it needs.
  const direct = id => [...new Set((jobs.get(id)?.needs ?? []).flatMap(n => open.has(n) ? [n, ...(open.get(n).settledBy ? [open.get(n).settledBy] : [])] : [n]))]
  const memo = new Map()
  const before = id => {
    if (memo.has(id)) return memo.get(id)
    const all = new Set(); memo.set(id, all)
    for (const n of direct(id)) { all.add(n); for (const m of before(n)) all.add(m) }
    return all
  }
  const after = id => [...jobs.keys()].filter(j => before(j).has(id))
  const seats = new Map(); for (const c of d.crew ?? []) for (const j of c.jobs ?? []) seats.set(j, [...(seats.get(j) ?? []), c])
  return { d, jobs, ends, open, settles, before, after, seats, J: [...jobs.values()], ends_: [...ends.values()], open_: [...open.values()] }
}

const machines = {
  /** What the work says and the disk does not. */
  untrue(w, intake) {
    const out = [], near = new Set((intake?.sources ?? []).filter(s => (s.depth ?? 0) < 2).map(s => s.id)), close = at => !intake?.sources || [].concat(at ?? []).some(a => near.has(String(a).split(':')[0]))
    for (const c of intake?.claims ?? []) if (c.holds === false && close(c.at)) out.push({ saw: `The work says "${c.says}". ${c.test ? `Counted (${c.test}): ` : 'Found: '}${c.got}.`, at: [c.at], stake: [], shown: true })
    for (const n of intake?.names ?? []) if (n.found === false && close(n.at)) out.push({ saw: `The work names ${n.word}, and it is not there.${n.note ? ` ${n.note}` : ''}`, at: n.at ?? [], stake: w.J.filter(j => [...(j.reads ?? []), ...(j.writes ?? [])].some(p => pathsMeet(p, n.word))).map(j => j.id), shown: true })
    const gone = (intake?.names ?? []).filter(n => n.found === false && n.kind === 'path').map(n => n.word)
    for (const j of w.J) for (const r of j.reads ?? []) if (gone.some(g => pathsMeet(g, r)) && !w.J.some(k => (k.writes ?? []).some(x => pathsMeet(x, r)))) out.push({ saw: `${j.id} reads ${r}, which is not there, and no job makes it.`, at: [j.id], stake: [j.id, ...w.after(j.id)], shown: true })
    return out
  },

  /** What is asked for and nobody does. */
  nobody(w, intake) {
    const out = []
    for (const e of w.ends_) if (!w.J.some(j => (j.for ?? []).includes(e.id))) out.push({ saw: `${e.id} (${e.what}) has to exist at the end, and no job makes it.`, at: [e.id, e.from?.at].filter(Boolean), stake: [], shown: false })
    const spots = [...w.ends_, ...w.open_, ...w.J].flatMap(x => x.from?.at ? [x.from.at] : []).concat((w.d.leftOut ?? []).flatMap(t => String(t).match(/S\d+:\d+(-\d+)?/g) ?? []))
    const spans = spots.map(s => { const m = /^(S\d+):(\d+)(?:-(\d+))?/.exec(s); return m && [m[1], +m[2], +(m[3] ?? m[2])] }).filter(Boolean)
    // Only what was handed in: a page that the work merely points to asks for nothing here.
    const handed = new Set((intake?.sources ?? []).filter(s => !s.depth).map(s => s.id))
    const items = (intake?.items ?? []).filter(i => !i.done && handed.has(i.source) && ['checkbox', 'number', 'row', 'ticket'].includes(i.form))
    const bare = items.filter((i, n) => { const next = items[n + 1]; const end = next?.source === i.source ? next.line - 1 : i.line; return !spans.some(([s, a, b]) => s === i.source && a <= end && b >= i.line) })
    if (bare.length && bare.length < items.length) out.push({ saw: `${many(bare.length, 'numbered or ticked item')} of the work ${bare.length === 1 ? 'is' : 'are'} in no job, no end and not named as left out: ${list(bare.map(i => `${i.source}:${i.line} "${i.text.slice(0, 70)}"`), 6)}.`, at: bare.map(i => `${i.source}:${i.line}`), stake: [], shown: true })
    return out
  },

  /** A job whose chain never reaches anything the work has to give. */
  idle(w) {
    const serves = new Map()
    const reaches = (id, seen = new Set()) => {
      if (w.ends.has(id)) return true
      if (serves.has(id)) return serves.get(id)
      if (seen.has(id)) return false; seen.add(id)
      const users = w.J.filter(j => (j.needs ?? []).includes(id)).map(j => j.id)
      const yes = w.open.has(id) ? users.some(j => reaches(j, seen)) : [...(w.jobs.get(id)?.for ?? []), ...users].some(x => reaches(x, seen))
      serves.set(id, yes); return yes
    }
    return w.J.filter(j => !reaches(j.id)).map(j => ({ saw: `${j.id} (${j.does}) serves no end and no job uses what it gives.`, at: [j.id, j.from?.at].filter(Boolean), stake: [j.id], shown: false }))
  },

  /** What is not decided, with all that hangs on it. This is where work gets made twice. */
  open(w) {
    return w.open_.map(o => {
      const hang = w.after(o.id).filter(j => j !== o.settledBy), makes = hang.filter(j => ['make', 'redo'].includes(w.jobs.get(j).kind))
      if (!hang.length) return { saw: `${o.id} (${o.question}) is undecided, and the drawing hangs nothing on it: either it does not matter, or a job does not say that it needs the answer.`, at: [o.id, o.from?.at].filter(Boolean), stake: [], shown: false }
      if (!o.settledBy) return { saw: `${o.id} (${o.question}) is undecided and no job settles it. ${many(hang.length, 'job')} hang${hang.length === 1 ? 's' : ''} on the answer, ${makes.length} of them making something: ${list(hang)}.`, at: [o.id, o.from?.at].filter(Boolean), stake: hang, shown: false, ways: o.ways }
      return { saw: `${o.id} (${o.question}) is settled by ${o.settledBy}, and ${many(hang.length, 'job')} hang${hang.length === 1 ? 's' : ''} on the answer: ${list(hang)}.`, at: [o.id, o.settledBy], stake: hang, shown: false, settled: true, ways: o.ways }
    })
  },

  /** What is changed after the last time it was proved, and a standard that is held against work whose makers never saw it. */
  late(w) {
    const out = [], checks = w.J.filter(j => j.kind === 'check'), changes = w.J.filter(j => ['make', 'redo'].includes(j.kind)), serves = (j, e) => (j.for ?? []).includes(e.id), sees = (c, e) => { const u = new Set([...(c.for ?? []), ...(c.needs ?? []), ...w.before(c.id)]); return serves(c, e) || changes.some(m => serves(m, e) && u.has(m.id)) }
    const said = new Map()
    for (const e of w.ends_) {
      const proofs = checks.filter(c => sees(c, e)); if (!proofs.length) continue
      const after = changes.filter(m => serves(m, e) && proofs.some(c => w.before(m.id).has(c.id)) && !proofs.some(c => w.before(c.id).has(m.id)))
      for (const m of after) said.set(m.id, [...(said.get(m.id) ?? []), e.id])
    }
    for (const [id, es] of said) { const m = w.jobs.get(id), last = checks.filter(c => w.before(id).has(c.id) && es.some(e => sees(c, w.ends.get(e)))); out.push({ saw: `${id} (${m.does}) may change ${list(es)} after ${list(last.map(c => c.id))} looked at ${es.length === 1 ? 'it' : 'them'}, and nothing looks again. Either it comes before the long proof, or the proof stands for something that is no longer there.`, at: [id, ...last.map(c => c.id)], stake: last.map(c => c.id), shown: false }) }
    const byStandard = new Map()
    for (const c of checks) { const makers = changes.filter(m => m.kind === 'make' && w.before(c.id).has(m.id)); if (!makers.length) continue
      const made = new Set(makers.flatMap(m => m.writes ?? [])), rule = (c.reads ?? []).filter(r => /\.(md|txt)$|skills|rules|checks?\//i.test(r) && !/(CLAUDE|AGENTS|README)\.md$/.test(r) && ![...made].some(x => pathsMeet(x, r)) && !makers.some(m => (m.reads ?? []).some(q => pathsMeet(q, r)) || (w.seats.get(m.id) ?? []).some(s => (s.carries ?? []).some(q => pathsMeet(q, r)))))
      for (const r of rule) byStandard.set(r, { by: [...(byStandard.get(r)?.by ?? []), c.id], makers: new Set([...(byStandard.get(r)?.makers ?? []), ...makers.map(m => m.id)]) }) }
    for (const [r, x] of byStandard) out.push({ saw: `${list(x.by)} judge${x.by.length === 1 ? 's' : ''} by ${r}, and none of those who make what is judged (${list([...x.makers])}) is given it.`, at: [...x.by, ...x.makers], stake: [], shown: false })
    return out
  },

  /** What is used before it is made, two hands in one file, and jobs that wait for each other: what order.mjs proves from the files. */
  order(w, intake) {
    const settled = id => w.open.get(id)?.settledBy ?? id, gone = (intake?.names ?? []).filter(n => n.kind === 'path' && n.found !== true).map(n => n.word)
    const o = order(w.J.map(j => ({ ...j, needs: (j.needs ?? []).map(settled) })), { there: p => gone.some(g => pathsMeet(g, p)) ? false : null }), out = []
    for (const l of o.loops) out.push({ saw: `${list(l.jobs, 8)} wait for each other. ${l.tear.job} without ${l.tear.without} opens it best.`, at: l.jobs, stake: l.jobs, shown: true })
    for (const h of o.hands) out.push({ saw: `${h.jobs.join(' and ')} both write ${list(h.files, 3)}, and nothing says which comes first.`, at: h.jobs, stake: h.jobs, shown: true })
    for (const h of o.hidden) out.push({ saw: `${h.job} reads ${list(h.uses, 3)}, which ${h.of} writes, and ${h.job} does not wait for it.${h.sure ? ' It is not there yet.' : ''}`, at: [h.of, h.job], stake: [h.job], shown: h.sure })
    for (const h of o.backward) out.push({ saw: `${h.job} reads ${list(h.uses, 3)}, which only ${h.of} makes, and ${h.of} waits for ${h.job}.`, at: [h.job, h.of], stake: [h.job, h.of], shown: true })
    for (const c of w.d.crew ?? []) if (c.count > 1) { const inOne = (c.jobs ?? []).filter(j => c.jobs.some(k => k !== j && w.before(j).has(k))); if (c.count >= (c.jobs ?? []).length && inOne.length) out.push({ saw: `${c.id} sends ${c.count} agents at once, and ${list(inOne)} need${inOne.length === 1 ? 's' : ''} what others of them make.`, at: [c.id, ...inOne], stake: inOne, shown: false }) }
    return out
  },

  /** One thing found, read or made by several. */
  twice(w, intake) {
    const out = [], size = new Map((intake?.names ?? []).filter(n => n.kind === 'path' && n.chars).map(n => [n.word, n.chars]))
    const chars = p => { for (const [q, c] of size) if (pathsMeet(p, q) && p.split('/').pop() === q.split('/').pop()) return c; return null }
    const readers = new Map()
    for (const c of w.d.crew ?? []) if (c.by !== 'program') for (const p of new Set([...(c.carries ?? []), ...(c.jobs ?? []).flatMap(j => w.jobs.get(j)?.reads ?? [])])) { const r = readers.get(p) ?? { n: 0, seats: [] }; const each = (c.carries ?? []).includes(p) ? c.count ?? 1 : Math.min(c.count ?? 1, c.jobs.reduce((n, j) => n + ((w.jobs.get(j)?.reads ?? []).includes(p) ? times(w.jobs.get(j)) : 0), 0)); r.n += each; r.seats.push(c.id); readers.set(p, r) }
    for (const [p, r] of [...readers].sort((a, b) => b[1].n * (chars(b[0]) ?? 1) - a[1].n * (chars(a[0]) ?? 1))) if (r.n > 1) { const k = chars(p); out.push({ saw: `${r.n} agents each read ${p}${k ? ` (${k * PER_CHAR < 1000 ? 'under 1' : `about ${Math.round(k * PER_CHAR / 1000)}`} thousand tokens)` : ''}.`, at: r.seats, stake: [], tokens: k ? Math.round(k * PER_CHAR) * (r.n - 1) : null, shown: k != null }) }
    for (let i = 0; i < w.J.length; i++) for (let k = i + 1; k < w.J.length; k++) {
      const a = w.J[i], b = w.J[k]; if (a.kind !== b.kind || !['find', 'make', 'check'].includes(a.kind)) continue
      if (a.kind === 'check' && a.needs?.length && b.needs?.length && !a.needs.some(x => b.needs.includes(x))) continue   // two looks at two different things
      const same = (a.reads ?? []).filter(p => (b.reads ?? []).some(q => pathsMeet(p, q))).length, like = alike(a.does, b.does)
      if (like >= .6 || (a.kind === 'find' && same >= 3 && same >= .7 * Math.min(a.reads.length, b.reads.length))) out.push({ saw: `${a.id} (${a.does}) and ${b.id} (${b.does}) ${like >= .6 ? 'say nearly the same' : `read ${same} of the same places`}.`, at: [a.id, b.id], stake: [b.id], shown: false })
    }
    for (const e of w.ends_) { const by = w.J.filter(j => j.kind === 'make' && (j.for ?? []).includes(e.id)); const meet = by.filter((a, i) => by.some((b, k) => k > i && (a.writes ?? []).some(p => (b.writes ?? []).some(q => pathsMeet(p, q))))); if (meet.length) out.push({ saw: `${e.id} (${e.what}) is made by ${list(by.map(j => j.id))}, and they write the same places.`, at: [e.id, ...by.map(j => j.id)], stake: by.slice(1).map(j => j.id), shown: false }) }
    return out
  },

  /** What a program does exactly and an agent does roughly. */
  exact(w) {
    const byAgent = j => (w.seats.get(j.id) ?? [{ by: 'session' }]).some(c => c.by !== 'program')
    const smell = /\b(count|counts|counting|sort|rename|renames|renaming|list (all|every)|inventory|convert|reformat|merge the|collect|tally|copy|move the files|extract .* from (each|every)|check that (each|every|all)|compare the lists?)\b/i
    return w.J.filter(byAgent).flatMap(j => j.exact ? [{ saw: `${j.id} (${j.does}) is given to an agent, and a program would do it exactly: ${j.exact}.`, at: [j.id], stake: [j.id], shown: false }]
      : smell.test(j.does) && j.exact === undefined ? [{ saw: `${j.id} (${j.does}) reads like something a program does exactly, and the drawing does not say whether one could.`, at: [j.id], stake: [j.id], shown: false }] : [])
  },

  /** What is not checked, and what is checked too late to have shaped anything. */
  check(w) {
    const out = [], checks = w.J.filter(j => j.kind === 'check')
    const under = c => new Set([...(c.for ?? []), ...(c.needs ?? []), ...w.before(c.id)])
    for (const e of w.ends_) { const makers = w.J.filter(j => j.kind === 'make' && (j.for ?? []).includes(e.id)); if (makers.length && !checks.some(c => under(c).has(e.id) || makers.some(m => under(c).has(m.id)))) out.push({ saw: `Nothing checks ${e.id} (${e.what})${e.known ? `, which is known to be right by: ${e.known}` : ''}.`, at: [e.id], stake: [], shown: false }) }
    const made = w.J.filter(j => j.kind === 'make'), firstLook = new Map()
    for (const m of made) { const c = checks.filter(c => under(c).has(m.id)); if (c.length) firstLook.set(m.id, c) }
    for (const c of checks) { const first = made.filter(m => firstLook.get(m.id)?.length === 1 && firstLook.get(m.id)[0] === c), n = first.reduce((s, m) => s + times(m), 0); if (n >= 4) out.push({ saw: `${c.id} (${c.does}) is the first look at ${many(n, 'made thing')} (${list(first.map(m => m.id))}): what it finds wrong in one, it may find in all of them.`, at: [c.id, ...first.map(m => m.id)], stake: first.map(m => m.id), shown: false }) }
    for (const c of checks) { const on = (c.for ?? []).filter(x => w.jobs.get(x)?.kind === 'check'); if (on.length) out.push({ saw: `${c.id} checks a check, ${list(on)}.`, at: [c.id, ...on], stake: [c.id], shown: false }) }
    return out
  },

  /** A start paid many times for little work, many alike with none first, and one conversation that holds too much. */
  crowd(w, _, price) {
    const out = [], alikes = []
    for (const c of w.d.crew ?? []) {
      if (c.by === 'program' || c.by === 'session') continue
      const jobs = (c.jobs ?? []).map(j => w.jobs.get(j)).filter(Boolean), steps = jobs.reduce((s, j) => s + (j.steps ?? 0) * times(j), 0), n = c.count ?? 1, p = price?.crew?.[c.id], each = p?.stepsEach ?? steps / n
      if (p?.units && p.starts / p.units >= .4 && n > 1) out.push({ saw: `${c.id} is ${n} agents of about ${Math.round(each)} steps each, and ${Math.round(100 * p.starts / p.units)} in 100 of what they take is only waking up.`, at: [c.id], stake: jobs.map(j => j.id), shown: false })
      else if (!p && n >= 4 && each && each <= 6) out.push({ saw: `${c.id} is ${n} agents of about ${Math.round(each)} steps each: most of what they take is waking up.`, at: [c.id], stake: jobs.map(j => j.id), shown: false })
      const same = jobs.filter(j => times(j) >= 4 || (j.times?.high ?? 0) >= 6)
      if (n >= 4 && same.length && !(c.after ?? []).some(a => w.d.crew.find(x => x.id === a)?.jobs?.some(j => jobs.some(k => k.id === j)))) alikes.push({ id: c.id, n, does: same.map(j => j.does), stake: jobs.map(j => j.id) })
      if (each >= 150) out.push({ saw: `${c.id} holds about ${Math.round(each)} steps in one conversation, which is read again at every step.`, at: [c.id], stake: jobs.map(j => j.id), shown: false })
    }
    if (alikes.length) out.push({ saw: `${alikes.map(a => `${a.id} sends ${a.n} alike at once (${list(a.does, 2)})`).join('; ')}. In none of them does one go first, so a brief that is wrong is wrong in all.`, at: alikes.map(a => a.id), stake: alikes.flatMap(a => a.stake), shown: false })
    return out
  }
}

/** Every finding, the largest stake first. `price` gives each job's share of the whole, and is left out on a first look. */
export function look(drawing, intake = null, price = null) {
  const w = weave(drawing), total = price?.total?.likely || 0
  const weight = id => total ? (price.jobs?.[id]?.units ?? 0) / total : 0, steps = w.J.reduce((s, j) => s + (j.steps ?? 0) * times(j), 0) || 1
  const share = ids => { const u = [...new Set(ids)]; return total ? u.reduce((s, j) => s + weight(j), 0) : u.reduce((s, j) => s + (w.jobs.get(j)?.steps ?? 0) * times(w.jobs.get(j) ?? {}), 0) / steps }
  const first = ['untrue', 'nobody', 'open', 'twice', 'exact', 'check', 'late', 'order', 'idle', 'crowd']
  const found = first.flatMap(m => machines[m](w, intake, price).map(f => ({ machine: m, ...f, share: share(f.stake ?? []) })))
  const rank = f => (f.shown && f.machine === 'untrue' ? 1 : 0) + (f.settled ? .5 : 1) * f.share + (f.machine === 'nobody' ? .3 : 0) + (f.tokens ? Math.min(.3, f.tokens / 2e6) : 0)
  return found.map(f => ({ ...f, rank: rank(f) })).sort((a, b) => b.rank - a.rank).map((f, i) => ({ id: `F${i + 1}`, ...f }))
}

/** What another way of the same work leaves out of the first, each `{ end, saw }`: an end it does not have, does not make, or no longer
 *  checks. Two ways are worth comparing by what they take only when this is empty, or when the one who drew them says why it is no loss. */
export function lost(first, other) {
  const a = weave(first), b = weave(other)
  const state = (w, e) => { const makers = w.J.filter(j => j.kind !== 'check' && (j.for ?? []).includes(e.id)); return { made: makers.length > 0, checked: w.J.some(c => { if (c.kind !== 'check') return false; const under = new Set([...(c.for ?? []), ...(c.needs ?? []), ...w.before(c.id)]); return under.has(e.id) || makers.some(m => under.has(m.id)) }) } }
  return a.ends_.flatMap(e => {
    const gone = saw => [{ end: e, saw }], same = b.ends.get(e.id) ?? b.ends_.find(x => alike(x.what, e.what) >= .7), was = state(a, e), is = same && state(b, same), name = `${e.id} (${e.what})`
    return !same ? gone(`${name} has to exist at the end of the first way, and the other has no such end.`) : same.id === e.id && same.what.trim() !== e.what.trim() ? gone(`${name} reads otherwise in the other way: "${same.what}".`) : was.made && !is.made ? gone(`${name}: a job makes it in the first way, and none in the other.`) : was.checked && !is.checked ? gone(`${name}: it is checked in the first way, and by nothing in the other.`) : []
  })
}

/** What is wrong with a drawing as a drawing, so that the one who draws puts it right before anything is read from it. */
export function faults(d) {
  const w = weave(d), all = new Set([...w.jobs.keys(), ...w.ends.keys(), ...w.open.keys()]), crews = new Set((d.crew ?? []).map(c => c.id)), out = []
  const ids = [...(d.ends ?? []), ...(d.open ?? []), ...(d.jobs ?? [])].map(x => x.id); for (const i of new Set(ids.filter((x, n) => ids.indexOf(x) !== n))) out.push(`two things are called ${i}`)
  if (!d.name) out.push('it has no name')
  if (!w.J.length) out.push('it has no jobs: say what has to be done')
  if (!w.ends_.length) out.push('it has no ends: say what has to exist when the work is over')
  for (const j of w.J) { for (const x of [...(j.for ?? []), ...(j.needs ?? [])]) if (!all.has(x)) out.push(`${j.id} names ${x}, which is not in the drawing`); if (!(j.steps >= 0)) out.push(`${j.id} has no steps`); if (j.stepsAt !== undefined && !EFFORTS.includes(j.stepsAt)) out.push(`${j.id} has its steps counted at ${j.stepsAt}, which is no effort: ${EFFORTS.join(', ')}`); if (!w.seats.has(j.id)) out.push(`nobody of the crew does ${j.id}`) }
  for (const o of w.open_) if (o.settledBy && !w.jobs.has(o.settledBy)) out.push(`${o.id} is settled by ${o.settledBy}, which is no job`)
  for (const c of d.crew ?? []) { for (const j of c.jobs ?? []) if (!w.jobs.has(j)) out.push(`${c.id} does ${j}, which is no job`); for (const a of c.after ?? []) if (!crews.has(a)) out.push(`${c.id} comes after ${a}, which is not in the crew`) }
  return out
}

const HEAD = {
  untrue: 'What the work says and the disk does not', nobody: 'What is asked for and nobody does', open: 'What is undecided, and what hangs on it', twice: 'What is found, read or made more than once',
  exact: 'What a program would do exactly', check: 'What nothing checks, or what is checked late', order: 'What is used before it is made', late: 'What is changed after it was proved, and what it is judged by', idle: 'What serves nothing', crowd: 'How the crew is cut'
}
/** The findings, to read. */
export function page(findings) {
  const of = f => f.tokens >= 500 ? ` [${Math.round(f.tokens / 1000)} thousand tokens read again]` : f.share >= .005 ? ` [${Math.round(100 * f.share)} in 100 of the work]` : ''
  const groups = [...new Set(findings.map(f => f.machine))]
  return [`${findings.length} findings, in groups, the one with most at stake first.`, '',
    ...groups.flatMap(g => { const fs = findings.filter(f => f.machine === g); return [`## ${HEAD[g]}`, ...fs.slice(0, 12).map(f => `- ${f.id} ${f.saw}${of(f)}${f.ways?.length ? ` It could be: ${f.ways.join('; ')}.` : ''}`), ...(fs.length > 12 ? [`- and ${fs.length - 12} more, with less at stake`] : []), ''] })].join('\n').trimEnd()
}
