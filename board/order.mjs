// Wrong order, seen by a program before the work runs. Takes the jobs of a drawing (board/SHAPES.md, section 3) and says what
// their own `reads`, `writes` and `needs` prove. Plain JavaScript, no dependency, touches no disk: `there(path)` is handed in.
//
//   hidden     B reads what A writes, and no chain of `needs` leads from B to A            (ninja, missing_deps.cc)
//              `sure` when the file is not there yet. Otherwise B may read the old file on purpose, which is worth a question
//   backward   B reads what only A makes, it is not there yet, and A waits for B
//   hands      two jobs write one file and nothing says which is first
//   loops      jobs that wait for each other (Tarjan), with the one need whose removal opens the loop best (tearing)
//
// A path is compared whole. `*` and a closing `/` are read as "everything under". A finer claim than the file is not read:
// scopes by line failed in a trial of 30 pairs (arXiv 2608.00947), and by file they held.
//
// Two things the caller does first: a need that names an open question (O1) becomes the job that settles it, because any need
// that is no job's id is left out here; and all paths are written from one root.

const under = p => p.replace(/\*.*$/, '').replace(/^\.\//, '')
const wide = p => p.includes('*') || p.endsWith('/')
const meet = (a, b) => { const x = under(a), y = under(b); return x === y || (wide(a) && y.startsWith(x)) || (wide(b) && x.startsWith(y)) }
const shared = (xs = [], ys = []) => xs.filter(x => ys.some(y => meet(x, y)))

/** The groups of jobs that wait for each other, by Tarjan. `need` maps an id to the ids it waits for. */
export function loops(ids, need) {
  let n = 0; const at = new Map(), low = new Map(), stack = [], on = new Set(), out = []
  const visit = v => {
    at.set(v, n); low.set(v, n++); stack.push(v); on.add(v)
    for (const w of need.get(v) ?? []) if (!at.has(w)) { visit(w); low.set(v, Math.min(low.get(v), low.get(w))) } else if (on.has(w)) low.set(v, Math.min(low.get(v), at.get(w)))
    if (low.get(v) === at.get(v)) { const g = []; let w; do { w = stack.pop(); on.delete(w); g.push(w) } while (w !== v); out.push(g) }
  }
  for (const v of ids) if (!at.has(v)) visit(v)
  return out
}

/** For one loop: each need in it, with how many jobs come free when it is taken out. The best first. */
export function tears(group, need) {
  const inside = new Set(group), cut = (a, b) => new Map(group.map(v => [v, [...(need.get(v) ?? [])].filter(w => inside.has(w) && !(v === a && w === b))]))
  return group.flatMap(a => [...(need.get(a) ?? [])].filter(b => inside.has(b)).map(b => ({ job: a, without: b, frees: group.length - Math.max(...loops(group, cut(a, b)).map(g => g.length)) }))).sort((x, y) => y.frees - x.frees)
}

export function order(jobs, { there = () => null } = {}) {
  const by = new Map(jobs.map(j => [j.id, j])), ids = [...by.keys()]
  const need = new Map(jobs.map(j => [j.id, new Set((j.needs ?? []).filter(n => by.has(n)))]))
  const reach = new Map(ids.map(id => { const seen = new Set(), go = v => { for (const w of need.get(v)) if (!seen.has(w)) { seen.add(w); go(w) } }; go(id); return [id, seen] }))
  const out = { hidden: [], backward: [], hands: [], loops: [] }
  for (const a of jobs) for (const b of jobs) {
    if (a === b) continue
    const both = shared(a.writes, b.writes), used = shared(a.writes, b.reads).filter(f => !both.includes(f))
    if (used.length && !reach.get(b.id).has(a.id)) {
      if (!reach.get(a.id).has(b.id)) out.hidden.push({ job: b.id, uses: used, of: a.id, sure: used.some(f => there(f) === false) })
      else { const gone = used.filter(f => there(f) === false && !jobs.some(c => c !== a && reach.get(b.id).has(c.id) && shared(c.writes, [f]).length)); if (gone.length) out.backward.push({ job: b.id, uses: gone, of: a.id }) }
    }
    if (a.id < b.id && both.length && !reach.get(a.id).has(b.id) && !reach.get(b.id).has(a.id)) out.hands.push({ jobs: [a.id, b.id], files: both })
  }
  out.loops = loops(ids, need).filter(g => g.length > 1 || need.get(g[0]).has(g[0])).map(g => ({ jobs: g, tear: tears(g, need)[0] }))
  return out
}
