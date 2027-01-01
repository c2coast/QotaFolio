// The player: plays a dynamic workflow's script before it runs, and launches nothing.
//
// A workflow's script already holds its way of working, so a program can run it with stand-in agents and count who
// would be launched, by role, who reads whom, and which unknown number drives the count. An agent's answer is made
// from the schema the script declares for it. Whatever that schema leaves to the agent (how many findings, whether a
// check passes, which of four verdicts) is an unknown with a name, and the script is played many times over them.
//
// It follows the runtime of Claude Code 2.1.358: its authoring reference, its public page on workflows, and the texts
// in its binary. What it assumes of real agents is in `HABITS` of play/answers.mjs, with where each figure comes from.
//
//   play(text, { args, plays, atOnce, budget, children, seed })   the shape of SHAPES.md, section 6
//   page(shape)                                                  the same, to read
//
// The parts: play/script.mjs (the script's text, made ready), play/answers.mjs (the unknowns, and an agent's answer),
// play/once.mjs (one play). They use the language alone, because a stranger's script is played in an engine that is given
// nothing else.
import { HABITS, at, marks, world } from './play/answers.mjs'
import { AGENTS, formOf, once } from './play/once.mjs'
import { compile, ready } from './play/script.mjs'

const WATCHED = 60

// ── Many plays ──────────────────────────────────────────────────────────────────────────────────────────────────────

const spread = list => { const s = [...list].sort((a, b) => a - b), q = p => s[Math.min(s.length - 1, Math.floor(p * s.length))]; return { low: q(0.1), likely: q(0.5), high: q(0.9) } }
const cut = (s, n) => s.length > n ? s.slice(0, n - 1).trimEnd() + '…' : s
const share = (xs, ys) => {
  // The share of the count's variance that goes with one unknown, which is its correlation ratio, less what chance gives.
  // Only the plays that came to ask it count for it: that it was not reached is the doing of whatever came before.
  const middle = l => l.reduce((a, b) => a + b, 0) / l.length, off = (l, m) => l.reduce((a, y) => a + (y - m) ** 2, 0), all = off(ys, middle(ys))
  const known = xs.map((x, i) => [x, ys[i]]).filter(([x]) => x !== undefined).sort((a, b) => a[0] - b[0]).map(p => p[1]), bins = []
  if (!all || known.length < 40) return 0
  for (let i = 0, n = Math.ceil(known.length / 10); i < known.length; i += n) bins.push(known.slice(i, i + n))
  const mean = middle(known), own = off(known, mean); if (!own) return 0
  const between = bins.reduce((a, b) => a + b.length * (middle(b) - mean) ** 2, 0) / own, chance = (bins.length - 1) / (known.length - 1)
  return Math.max(0, (between - chance) / (1 - chance)) * own / all
}

// The prompt's fixed words: what every prompt of the role holds, with … where they differ.
function fixedWords(prompts) {
  const clean = prompts.map(p => p.replace(/⟦\w+⟧[\w$.[\]]*/g, '…'))
  const lines = clean[0].split('\n'), rest = clean.slice(1).map(p => new Set(p.split('\n')))
  const ends = line => { const other = rest.map(r => [...r].map(l => { let a = 0; while (a < l.length && l[a] === line[a]) a++; let b = 0; while (b < l.length - a && b < line.length - a && l[l.length - 1 - b] === line[line.length - 1 - b]) b++; return [a, b] }).sort((x, y) => y[0] + y[1] - x[0] - x[1])[0] ?? [0, 0]); const a = Math.min(...other.map(o => o[0])), b = Math.min(...other.map(o => o[1])); return a + b > 7 ? line.slice(0, a) + '…' + line.slice(line.length - b) : '…' }
  return lines.map(l => rest.every(r => r.has(l)) ? l : ends(l)).join('\n').replace(/(?:…\n?){2,}/g, '…\n').trim()
}

export async function play(text, { args, plays = 500, atOnce = 16, budget = null, children = {}, seed = 1, name } = {}) {
  const kids = {}, shape = { name: name ?? 'workflow', does: '', plays: 0, played: 0, agents: { low: 0, likely: 0, high: 0 }, most: 0, roles: [], unknowns: [], deep: 0, atOnce: 0, sights: [], asks: [], missing: [], stops: null }
  let script
  try { script = ready(text, name); compile(script); for (const [k, t] of Object.entries(children)) compile(kids[k] = ready(t, k)) } catch (e) { return { ...shape, stops: e.message } }
  Object.assign(shape, { name: script.name, does: script.does, asks: script.asks })
  const options = { args, atOnce, budget, children: kids }, roles = new Map(), run = (w, o) => once(script, options, roles, world(w), o)

  const likely = await run({}, { watch: true }), all = [], watched = [likely]
  // 500 plays give the same range as 2,000, as near as two sets of 2,000 give it. A large script settles sooner, and its
  // plays are the long ones: it stops when 10,000 agents have been played, after 200 plays at the least.
  for (let i = 0, sent = 0; i < plays && (i < 200 || sent < 10000); sent += all.at(-1).n, i++) { const p = await run({ seed: seed * 1e6 + i }, { watch: i < WATCHED }); if (i < WATCHED) watched.push(p); const per = new Map(); for (const c of p.calls) per.set(c.role, (per.get(c.role) ?? 0) + 1); all.push({ n: p.calls.length, per, leaning: p.leaning, ended: p.ended, error: p.error, missing: p.missing }) }
  shape.plays = all.length

  // The ends of each range: every yes and every no, each option of every choice, short lists and long.
  const loops = new Map(); let most = Math.max(likely.calls.length, ...all.map(p => p.n))
  const far = []
  for (const yes of [true, false]) for (let k = 0; k < 5; k++) for (const list of [1, 3]) for (const number of [0.02, 0.98]) far.push({ yes, 'one of': k, list, number })
  if (likely.calls.length || most) for (const every of far) {
    const p = await run({ every }); most = Math.max(most, p.calls.length)
    p.turns.forEach((n, k) => { if (n > 100 && p.launchedIn[k].size > 100 && !loops.has(k)) loops.set(k, { ...script.loops[k], when: every }) })
  }
  shape.most = most

  const ordered = [...roles.values()].filter(r => all.some(p => p.per.has(r)) || likely.calls.some(c => c.role === r)), labels = new Map()
  for (const r of ordered) {
    const own = [...r.labels]; let l = own.length === 1 ? own[0] : own.length ? cut(own.slice(0, 4).join(', '), 60) + (own.length > 4 ? ', …' : '') : r.type ?? (r.phase ? String(r.phase).toLowerCase() : 'agent')
    l = l.trim() || 'agent'; if ([...labels.values()].includes(l)) l += r.model && ![...labels.values()].includes(`${l} on ${r.model}`) ? ` on ${r.model}` : ` (line ${r.line})`; while ([...labels.values()].includes(l)) l += "'"; labels.set(r, l)
  }
  const byId = new Map(ordered.map(r => [r.id, r])), title = a => `${labels.get(a.role)}.${a.path}`

  // Which unknown drives the count, and the count as a function of it, with every other at its likely value.
  const counts = all.map(p => p.n), asks = new Map(ordered.flatMap(r => [...r.asks]))
  const ranked = [...asks.values()].map(a => ({ a, drives: share(all.map(p => p.leaning.get(a.key)), counts) })).filter(x => x.drives >= 0.02).sort((x, y) => y.drives - x.drives)
  for (const { a, drives } of ranked.slice(0, 8)) {
    const values = a.kind === 'yes' ? [false, true] : a.kind === 'one of' ? a.of.map((_, i) => i) : a.kind === 'number' ? [...new Set([0, 0.25, 0.5, 0.75, 1].map(u => at(u, a)))] : a.known && a.high - a.low < 9 ? Array.from({ length: a.high - a.low + 1 }, (_, i) => a.low + i) : [0, 1, 2, 3, 5, 8, 12, 20].filter(n => n <= (a.hard ?? 20))
    const gives = []; for (const v of values.slice(0, 9)) gives.push([a.kind === 'one of' ? String(a.of[v]).replace(/^⟦.*/, 'another word') : v, (await run({ fixed: { [a.key]: v } })).calls.length])
    if (drives < 0.1 && new Set(gives.map(g => g[1])).size === 1) continue
    shape.unknowns.push({ name: title(a), kind: a.kind, assumed: a.kind === 'list' ? a.known ? [a.low, a.high] : a.hard ? [a.low, a.hard] : a.inner ? [HABITS.inner[1], HABITS.inner[8]] : [HABITS.list[1], HABITS.list[8]] : a.kind === 'number' ? [a.low, a.high] : a.kind === 'yes' ? [a.share] : a.of.map(o => String(o).replace(/^⟦.*/, 'another word')), bound: a.kind === 'list' && (a.known || a.hard) ? "the script's own words" : null, drives: +drives.toFixed(2), gives })
  }

  shape.agents = spread(counts)
  shape.atOnce = Math.max(...[likely].map(p => { let m = 0; for (const c of p.calls) { let n = 0; for (const d of p.calls) if (d.start <= c.start && d.end > c.start) n++; m = Math.max(m, n) } return m }))
  const depth = p => { const d = []; for (const c of p.calls) d[c.id] = 1 + (c.released === null ? 0 : d[c.released]); return Math.max(0, ...d) }
  shape.deep = spread(watched.map(depth)).likely

  const reads = new Map(ordered.map(r => [r, new Map()])), after = new Map(ordered.map(r => [r, null]))
  for (const p of watched) {
    const ends = new Map(); for (const c of p.calls) { const e = ends.get(c.role) ?? { first: Infinity, last: 0 }; ends.set(c.role, { first: Math.min(e.first, c.start), last: Math.max(e.last, c.end) }) }
    for (const c of p.calls) for (const id of c.reads) { const from = p.calls[id]; if (from) reads.get(c.role)?.set(from.role, (reads.get(c.role).get(from.role) ?? 0) + 1) }
    for (const [r, e] of ends) { const done = new Set([...ends].filter(([o, x]) => o !== r && x.last <= e.first).map(([o]) => o)); const was = after.get(r); after.set(r, was ? new Set([...was].filter(o => done.has(o) || !ends.has(o))) : done) }
  }
  for (const r of ordered) {
    const words = r.prompts.length ? fixedWords(r.prompts) : '', own = all.map(p => p.per.get(r) ?? 0), behind = [...(after.get(r) ?? [])]
    shape.roles.push({
      id: r.id, label: labels.get(r), phase: r.phase, script: r.script === script.name ? null : r.script, line: r.line, model: r.model, effort: r.effort, type: r.type, isolation: r.isolation,
      count: { ...spread(own), mean: +(own.reduce((n, x) => n + x, 0) / own.length).toFixed(2) }, share: +(own.filter(Boolean).length / all.length).toFixed(2),
      reads: [...reads.get(r).keys()].filter(x => labels.has(x)).map(x => labels.get(x)),
      // Only the nearest: what the ones before it already wait for is not said again.
      after: behind.filter(o => !behind.some(b => b !== o && after.get(b)?.has(o))).map(o => labels.get(o)),
      prompt: cut(words, 1200), words: words.length, chars: r.chars.length ? spread(r.chars) : null, answers: r.schema ? Object.keys(r.schema.properties ?? {}) : 'prose',
    })
  }

  const saw = (kind, says, of = [], more = {}) => shape.sights.push({ kind, saw: says, roles: of.map(r => labels.get(r)), ...more })
  // The same prompt, sent more than once at the same time.
  for (const r of ordered) {
    let plays = 0, top = 0
    for (const p of watched) { const times = new Map(); for (const c of p.calls) if (c.role === r) { const k = c.released + '\u0001' + c.prompt; times.set(k, (times.get(k) ?? 0) + 1) } const n = Math.max(0, ...times.values()); if (n > 1) { plays++; top = Math.max(top, n) } }
    if (plays > watched.length / 4) saw('same prompt', `${top} agents of "${labels.get(r)}" are sent the very same prompt at once`, [r])
  }
  // An answer nobody reads, whole or in part.
  const read = new Map(ordered.map(r => [r, { parts: new Set(), marked: false, back: false, ran: 0 }]))
  for (const p of watched) {
    for (const [r, parts] of p.seen) for (const x of parts) read.get(r)?.parts.add(x)
    for (const c of p.calls) { const e = read.get(c.role); if (!e) continue; e.ran++; if (p.returned.has(String(c.id))) e.back = true; for (const id of c.reads) { const from = p.calls[id] && read.get(p.calls[id].role); if (from) from.marked = true } }
  }
  for (const r of ordered) {
    const e = read.get(r), fields = Object.keys(r.schema?.properties ?? {}); if (!e.ran) continue
    if (!e.parts.size && !e.marked && !e.back) saw('unread answer', `nothing reads what "${labels.get(r)}" answers: no later prompt, no branch, not the result${r.schema ? '' : ' (whether it is tested for being empty is not seen)'}`, [r])
    else { const un = fields.filter(f => ![...e.parts].some(x => x === f || x.startsWith(f + '.') || x.startsWith(f + '['))); if (un.length && e.parts.size) saw('unread part', `"${labels.get(r)}" must answer ${un.map(f => `\`${f}\``).join(', ')}, and the script never looks at ${un.length > 1 ? 'them' : 'it'}`, [r], { fields: un }) }
  }
  for (const [, l] of loops) saw('no limit', `the loop at line ${l.line}, \`${l.head}\`, has no limit of its own: answers exist that keep it launching up to the runtime's ${AGENTS} agents`, [], { line: l.line })
  // Agents share a cached start only on the same model, effort, type, tools, working folder and form of answer.
  const near = new Map(); for (const r of ordered) { const k = `${r.model ?? "the session's model"} at ${r.effort ?? "the session's effort"}`; near.set(k, [...(near.get(k) ?? []), r]) }
  for (const [k, l] of near) { const starts = new Set(l.map(r => r.prefix)); if (starts.size > 1) { const why = [['type', 'type'], ['isolation', 'working folder'], ['schema', 'form of answer']].filter(([f]) => new Set(l.map(r => f === 'schema' ? formOf(r.schema) : r[f])).size > 1).map(x => x[1]); saw('no shared start', `${l.length} roles run ${k} and have ${starts.size} different starts, so none reads another's cache: they differ in ${why.join(', ') || 'tools'}`, l, { starts: starts.size }) } }
  // A stage that waits for all of the one before, though each of its agents reads one of them.
  const waits = new Map()
  for (const p of watched) {
    const inGroup = new Map(); for (const c of p.calls) for (let g = c.group; g; g = g.outer) if (g.what === 'parallel') inGroup.set(g.n, [...(inGroup.get(g.n) ?? []), c])
    for (const [, l] of inGroup) {
      const first = new Map(); for (const c of l) first.set(c.role, [...(first.get(c.role) ?? []), c])
      for (const [r, before] of first) {
        if (before.length < 2) continue
        const ids = new Set(before.map(c => String(c.id))), ready = Math.max(...before.map(c => c.end)), next = new Map()
        for (const c of p.calls) if (c.role !== r && c.start >= ready && !l.includes(c)) { const n = [...c.reads].filter(id => ids.has(id)).length; if (n) next.set(c.role, [...(next.get(c.role) ?? []), n]) }
        for (const [to, ns] of next) { const k = r.id + '>' + to.id, w = waits.get(k) ?? { r, to, one: 0, many: 0 }; ns.length > 1 && ns.every(n => n === 1) ? w.one++ : w.many++; waits.set(k, w) }
      }
    }
  }
  for (const { r, to, one, many } of waits.values()) {
    if (one < 3 || many > one / 10) continue
    const between = script.sites[r.site] && script.sites[to.site] ? script.code.slice(script.sites[r.site].at, script.sites[to.site].at) : '', need = [[/new (Set|Map)\b|\.has\(|dedup/i, 'drops doubles'], [/\.sort\(/, 'sorts'], [/\.slice\(/, 'cuts the list'], [/\.length\s*[<>=!]/, 'looks at how many there are']].filter(([p]) => p.test(between)).map(x => x[1])
    saw('needless wait', `"${labels.get(to)}" starts when all of "${labels.get(r)}" are done, though each of its agents reads one of them.${need.length ? ` Between the two the script ${need.join(' and ')}, which may be what the wait is for` : ' Nothing between the two looks across them, so a pipeline would let each go on at once'}`, [r, to], { reason: need })
  }
  // What one agent that comes back with nothing does to the run.
  if (likely.ended === 'done') for (const r of new Set(likely.calls.map(c => c.role))) {
    const p = await run({}, { fails: c => c.role === r ? 'nothing' : null })
    if (p.ended === 'threw') saw('falls over', `when "${labels.get(r)}" comes back with nothing, the script ends with an error: ${cut(p.error, 140)}`, [r])
  }

  const bad = all.filter(p => p.ended !== 'done'), why = new Map(); for (const p of bad) { const k = p.ended === 'never' ? 'it waits for something that never comes' : p.error.replace(/⟦\w+⟧[\w$.[\]]*/g, '…'); why.set(k, (why.get(k) ?? 0) + 1) }
  if (bad.length) { const [k, n] = [...why].sort((a, b) => b[1] - a[1])[0]; shape.stops = `${n === all.length ? 'every play' : `${Math.max(1, Math.round(100 * n / all.length))}% of the plays`} ended early: ${cut(k, 300)}` }
  shape.missing = [...new Set(all.flatMap(p => [...p.missing]))]
  shape.played = all.length - bad.length
  return shape
}

/**
 * The launch that the script's agents make, in the words of `qota usage`: a count, a model and an effort for each kind. `others`
 * are those of which neither the script nor the one who asks says the model and the effort. A kind is counted by its mean over the
 * plays, because a role that runs in one play of three has a likely count of none.
 */
export function launch(shape, asker = {}) {
  const groups = new Map(); let others = 0
  for (const { count, model, effort } of shape.roles) {
    const family = /fable|opus|sonnet|haiku/i.exec(model ?? asker.model ?? '')?.[0].toLowerCase(), at = /^(low|medium|high|xhigh|max)$/i.exec(effort ?? asker.effort ?? '')?.[0].toLowerCase()
    if (family && at) groups.set(`${family} ${at}`, (groups.get(`${family} ${at}`) ?? 0) + count.mean); else others += count.mean
  }
  const whole = n => n ? Math.max(1, Math.round(n)) : 0
  return { words: [...groups].filter(([, n]) => n).flatMap(([kind, n]) => [String(whole(n)), ...kind.split(' ')]), others: whole(others) }
}

// ── To read ─────────────────────────────────────────────────────────────────────────────────────────────────────────

export function page(shape) {
  const range = c => c.low === c.high ? `${c.low}` : `${c.low} to ${c.high}, likely ${c.likely}`, out = [], say = s => out.push(s)
  say(`# ${shape.name}`); if (shape.does) say(cut(shape.does, 300))
  if (!shape.plays) { say(`\nIt does not play: ${shape.stops}`); return out.join('\n') }
  say(`\n**${range(shape.agents)} agents**, and ${shape.most} at the most seen. ${shape.atOnce} at once, ${shape.deep} one after another. ${shape.plays} plays, ${shape.played} to the end.`)
  if (shape.stops) say(`\nStops: ${shape.stops}.${shape.asks.length && shape.played === 0 ? ` The script reads these of its args: ${shape.asks.join(', ')}.` : ''}`)
  if (shape.missing.length) say(`\nNot counted: the agents of ${shape.missing.map(m => `"${m}"`).join(', ')}, child workflows whose scripts were not given.`)
  say('\n## Roles\n\n| Role | Agents | Runs on | Reads | Fixed words |\n| --- | --- | --- | --- | --- |')
  for (const r of shape.roles) say(`| ${r.label}${r.share < 1 ? ` (in ${Math.round(r.share * 100)}% of plays)` : ''} | ${range(r.count)} | ${[r.model ?? "session's model", r.effort, r.type, r.isolation].filter(Boolean).join(', ')} | ${r.reads.join(', ') || '-'} | ${r.words} characters |`)
  say('\n## What drives the count\n')
  if (!shape.unknowns.length) say('Nothing an agent answers changes it.')
  for (const u of shape.unknowns) say(`- **${u.name}** (${Math.round(u.drives * 100)}% of the spread; ${u.bound ? `${u.bound} bound it: ${u.assumed.join(' to ')}` : u.kind === 'list' ? `nothing bounds it, taken as ${u.assumed.join(' to ')}` : u.kind === 'yes' ? `yes taken at ${Math.round(u.assumed[0] * 100)}%` : u.kind === 'number' ? `from ${u.assumed.join(' to ')}` : u.assumed.map(x => cut(x, 24)).join(', ')}): ${u.gives.map(([x, n]) => `${x === true ? 'yes' : x === false ? 'no' : cut(String(x), 24)} gives ${n}`).join(', ')}`)
  say('\n## What the player sees\n'); if (!shape.sights.length) say('Nothing.')
  for (const s of shape.sights) say(`- ${s.saw}.`)
  return out.join('\n')
}

const { stringify } = JSON   // as it is before a script runs

/** `play` for an engine that hands over text alone: options and answer are JSON. */
export const playJSON = async (text, options) => {
  const shape = await play(text, JSON.parse(options))
  for (const kind of [Object, Array, String, Number, Boolean]) delete kind.prototype.toJSON   // a script that left one behind would word this answer
  return stringify(shape)
}
