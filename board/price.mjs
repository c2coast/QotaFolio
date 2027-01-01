/**
 * Prices a drawing (`SHAPES.md`, sections 3 and 5): what each job and each line of the crew takes, and what makes it large.
 *
 * The quantities come from the work: the steps of a job, the files it reads and how large they stand on the disk, how many alike.
 * The crew adds what a crew costs: a start for each agent, a conversation that is read again at every step, one file read by
 * several, the lead's handling of briefs and reports. `rates` turns tokens into units. It holds what a model does at a step and
 * nothing of the work: a person's own, made by `rates.mjs`, or `rates-default.json`, which holds nobody's.
 *
 * One conversation, which is the whole of the arithmetic. Every token in it is written once and read again at each later request.
 * So a token costs its write and a read for every request still to come, and that is booked to what brought it in: the start, a
 * file, or a step. What a step brings back shrinks as a conversation goes on, because an agent reads itself in first. So work
 * that is split among more agents pays for more reading in, and work kept in one pays for a longer conversation read again.
 *
 * Called `price(drawing, rates, sizes)`, where `sizes(path)` gives the files behind a path, folder or glob. Nothing but
 * `sizesIn`, which makes that function for a folder, touches the disk, and it opens no file.
 */

import { glob, guarded, isAbsolute, isWide, join, real, walk } from './path.mjs'
import { host } from './host.mjs'

const DRAWS = 1000, SAME_FACTOR = { low: 0.1, high: 0.9 }, PICTURE = /\.(png|jpe?g|webp|gif|heic)$/i

/** The whole price, in the shape of section 5. */
export function price(drawing, rates, sizes = () => null, { draws = DRAWS } = {}) {
  const work = read(drawing, rates, sizes), likely = once(work, rates, null)
  const totals = Array.from({ length: draws }, (_, d) => once(work, rates, d).total).sort((a, b) => a - b)
  const at = q => totals[Math.floor(q * (draws - 1))]
  const total = { low: Math.min(at(SAME_FACTOR.low), likely.total), likely: likely.total, high: Math.max(at(SAME_FACTOR.high), likely.total) }
  return { name: drawing.name, jobs: likely.jobs, crew: likely.crew, handling: likely.handling, total, week: weeks(likely.points, total, rates), borrowed: rates.week ? Object.keys(likely.points).filter(m => !rates.models[m].agents) : [], files: likely.files, notes: work.notes }
}

/** Two crews for one work on the same draws: how many times the first the second takes, and in how many draws it takes less. */
export function beside(one, other, rates, sizes = () => null, { draws = DRAWS } = {}) {
  const a = read(one, rates, sizes), b = read(other, rates, sizes)
  const times = Array.from({ length: draws }, (_, d) => once(b, rates, d).total / once(a, rates, d).total).sort((x, y) => x - y)
  const at = q => times[Math.floor(q * (draws - 1))]
  return { likely: once(b, rates, null).total / once(a, rates, null).total, low: at(SAME_FACTOR.low), high: at(SAME_FACTOR.high), less: times.filter(t => t < 1).length / draws }
}

// What the drawing holds, made ready once for every draw.

function read(drawing, rates, sizes) {
  const notes = [], jobs = new Map(drawing.jobs.map(j => [j.id, j])), seen = new Map(), made = new Set(drawing.jobs.flatMap(j => j.writes ?? []))
  const files = path => {
    if (!seen.has(path)) {
      const behind = sizes(path), found = (behind || []).map(f => ({ path: f.path, tokens: PICTURE.test(f.path) ? rates.picture : Math.min(f.chars * rates.tokensPerChar, rates.longestRead) }))
      if (!found.length && !made.has(path)) notes.push(`${path} ${behind === false ? 'lies outside the work and was not listed' : 'was not found'}, so it counts as one ordinary step.`)
      seen.set(path, found)
    }
    return seen.get(path)
  }
  const crew = drawing.crew.map(c => {
    const unknown = (c.jobs ?? []).filter(id => !jobs.has(id))
    if (unknown.length) throw new Error(`${c.id} is given ${unknown.join(', ')}, which the drawing does not hold`)
    return { ...c, count: c.count ?? 1, jobs: (c.jobs ?? []).map(id => jobs.get(id)), carries: (c.carries ?? []).flatMap(files) }
  })
  // A job that two lines hold is shared between their agents.
  const hands = new Map(drawing.jobs.map(j => [j.id, crew.filter(c => c.jobs.includes(j)).reduce((n, c) => n + c.count, 0)]))
  for (const j of drawing.jobs) if (!hands.get(j.id)) notes.push(`${j.id} (${j.does}) has nobody in the crew, and is not priced.`)
  const reads = new Map(drawing.jobs.map(j => [j.id, (j.reads ?? []).map(path => {
    const found = files(path)
    // A glob that the items were counted by is read one part for each item. Anything else is read whole by everyone who does the job.
    return { found, isSpread: (j.times?.n ?? 1) > 1 && found.length >= j.times.n && (j.times.how ?? '').includes(path) }
  })]))
  return { drawing, jobs: drawing.jobs, crew: inOrder(crew), hands, reads, notes, lead: { ...rates.lead, ...drawing.lead } }
}

/** The crew's lines, each after those it waits for. A line that waits for itself in a round keeps its place. */
function inOrder(crew) {
  const done = new Set(), out = [], byId = new Map(crew.map(c => [c.id, c]))
  const put = (c, above) => {
    if (done.has(c.id) || above.has(c.id)) return
    for (const id of c.after ?? []) if (byId.has(id)) put(byId.get(id), new Set([...above, c.id]))
    if (!done.has(c.id)) { done.add(c.id); out.push(c) }
  }
  for (const c of crew) put(c, new Set())
  return out
}

// One pricing: at the drawing's own figures when `draw` is null, or at one draw of what it does not know.

function once(work, rates, draw) {
  const jobs = Object.fromEntries(work.jobs.map(j => [j.id, { units: 0 }])), crew = {}, points = {}, files = new Map()
  // Every model is off the same way in one draw, and further where its rates are everybody's.
  const off = draw === null ? 0 : normal(`all ${draw}`), all = model => Math.exp(rates.spread[rates.models[model].agents ? 'own' : 'public'] * off)
  const times = new Map(work.jobs.map(j => [j.id, count(j, draw)]))
  const stepsOf = (j, model, effort) => j.steps * all(model) * (draw === null ? 1 : Math.exp(rates.spread.job * normal(`${j.id} ${draw}`))) * harder(rates, model, effort, j.stepsAt)
  const lead = work.lead, leadRate = { ...rate(rates, lead.model, lead.effort), keeps: lead.keeps }
  let context = lead.context, handling = 0
  const book = (model, units) => { points[model] = (points[model] ?? 0) + units }

  for (const c of work.crew) {
    const line = crew[c.id] = { units: 0, starts: 0, reading: 0, steps: 0, handling: 0, agents: 0, stepsEach: 0, context: 0 }
    if (c.by === 'program') continue
    const isOwn = c.by === 'session', model = isOwn ? lead.model : c.model ?? 'opus', effort = isOwn ? lead.effort : c.effort ?? 'high', r = isOwn ? leadRate : rate(rates, model, effort)
    // One agent for each item means that more items bring more agents.
    const grows = c.jobs.length && c.jobs.every(j => work.hands.get(j.id) === (j.times?.n ?? 1)), agents = isOwn ? 1 : grows ? c.count * times.get(c.jobs[0].id) / (c.jobs[0].times?.n ?? 1) : c.count
    if (!agents) continue
    // How much of each file one agent has opened. A file is opened once in a conversation, and by everybody who has a part in its job.
    const held = new Map(c.carries.map(f => [f.path, 1])), items = c.jobs.reduce((n, j) => n + times.get(j.id) * c.count / work.hands.get(j.id), 0)
    const stretches = c.jobs.map(j => {
      const n = times.get(j.id), share = isOwn ? n * c.count / work.hands.get(j.id) : n * c.count / (work.hands.get(j.id) * agents)
      const opened = [], withPart = Math.min(1, share * agents / Math.max(1e-9, Math.min(agents, items)))
      for (const { found, isSpread } of work.reads.get(j.id)) for (const f of found) {
        const had = held.get(f.path) ?? 0, part = Math.min(1 - had, isSpread ? share / n : withPart)
        if (part > 0) { held.set(f.path, had + part); opened.push({ ...f, part }) }
      }
      const steps = share * stepsOf(j, model, effort), looks = opened.reduce((n, f) => n + f.part, 0)
      // Nobody opens more files than he takes steps, two to a step at most: a folder named whole is read in part.
      const cut = looks > 2 * steps && looks > 0 ? 2 * steps / looks : 1
      return { job: j, steps, opened: opened.map(f => ({ ...f, part: f.part * cut })), looks: Math.min(steps, looks * cut) }
    })
    const talk = talked(r, rates, stretches, isOwn ? { context } : { start: rates.types?.[c.type]?.start ?? r.start, carried: c.carries.reduce((n, f) => n + f.tokens, 0) + lead.brief })
    if (isOwn) context = talk.context
    line.model = model; line.effort = effort; line.agents = agents; line.stepsEach = talk.steps; if (talk.compacted) line.compacted = talk.compacted; line.context = talk.context; line.requests = talk.requests
    line.starts = agents * talk.starts; line.reading = agents * talk.reading; line.steps = agents * talk.stepping; line.units = line.starts + line.reading + line.steps
    book(model, line.units)
    stretches.forEach((s, i) => { jobs[s.job.id].units += agents * (talk.jobs[i] + (talk.starts + talk.carrying) * (talk.steps ? s.steps / talk.steps : 1 / stretches.length)) })
    for (const [path, units, readers] of talk.files) { const f = files.get(path) ?? { path, units: 0, readers: 0 }; f.units += agents * units; f.readers += agents * readers; files.set(path, f) }
    for (const f of c.carries) { const g = files.get(f.path) ?? { path: f.path, units: 0, readers: 0 }; g.units += agents * f.tokens * talk.carriedToken; g.readers += agents; files.set(f.path, g) }

    if (isOwn) continue
    // The lead writes the briefs in one request, and is awake again for the reports: each alone, or a workflow's all at once.
    const isWorkflow = c.by === 'workflow', requests = isWorkflow ? 1 : lead.requestsEach * Math.min(agents, lead.mostAwake) + Math.max(0, agents - lead.mostAwake), p = Object.fromEntries(Object.entries(leadRate.price).map(([kind, dollars]) => [kind, dollars / 1e6]))
    const reports = agents * (isWorkflow ? 0 : lead.report) + (isWorkflow ? lead.report : 0), came = requests * lead.written + reports
    const units = context * p.read * (1 + requests) + (isWorkflow ? 0 : agents * lead.brief * p.output) + came * (p[lead.keeps] + p.read * requests / 2) + requests * lead.output * p.output
    handling += units; line.handling = units; book(lead.model, units); context += came + (isWorkflow ? 0 : agents * lead.brief)
  }
  const total = Object.values(crew).reduce((n, c) => n + c.units, 0) + handling
  return { jobs, crew, handling, total, points, files: [...files.values()].sort((a, b) => b.units - a.units) }
}

/**
 * A conversation that outgrows what one can hold is compacted: it reads itself once more, writes what matters down, and goes on
 * with that alone, so the files it still needs are opened again. Priced as the conversations it then is, one after the other.
 */
function talked(r, rates, stretches, from, left = 20) {
  const whole = conversation(r, stretches, from), holds = rates.holds, after = rates.compacted
  if (whole.context <= holds || !left || whole.steps < 2) return whole
  const begun = (from.context ?? 0) + (from.start ?? 0) + (from.carried ?? 0), at = Math.max(1, whole.steps * Math.max(.05, (holds - begun) / (whole.context - begun)))
  let x = 0
  const cut = stretches.map(s => { const part = s.steps ? Math.min(1, Math.max(0, (at - x) / s.steps)) : x < at ? 1 : 0; x += s.steps; return part })
  const share = (s, p) => ({ ...s, steps: s.steps * p, looks: s.looks * p, opened: s.opened.map(f => ({ ...f, part: f.part * p })) })
  const one = conversation(r, stretches.map((s, i) => share(s, cut[i])), from), two = talked(r, rates, stretches.map((s, i) => share(s, 1 - cut[i])), { context: after, isNew: true }, left - 1)
  const turn = (one.context * r.price.read + after * (r.price.output / 10 + r.price[r.keeps])) / 1e6
  return {
    steps: whole.steps, requests: one.requests + two.requests + 1, context: two.context, compacted: 1 + (two.compacted ?? 0), starts: one.starts + two.starts + turn, carrying: one.carrying, carriedToken: one.carriedToken,
    reading: one.reading + two.reading, stepping: one.stepping + two.stepping, jobs: one.jobs.map((n, i) => n + two.jobs[i]), files: [...one.files, ...two.files].filter(f => f[2] > 0)
  }
}

/**
 * One conversation from its first request to its last. Steps lie on a line from 0 to `steps`, and `perRequest` of them share a
 * request, so what arrives at step x is read again by (steps - x) / perRequest requests. A conversation that goes on with a
 * `context` reads it at its first request too, unless it `isNew`: what compacting wrote is paid for there.
 */
function conversation(r, stretches, { start = 0, carried = 0, context = 0, isNew = false }) {
  const steps = stretches.reduce((n, s) => n + s.steps, 0), requests = steps / r.perRequest + 1, kept = r.perStep + r.output, { first, fades } = r.back
  let x = 0
  const laid = stretches.map(s => {
    const from = x, looked = x + s.looks, to = x += s.steps, ln = Math.log((fades + to) / (fades + looked))
    // What the other steps bring back: first / (1 + x / fades) tokens at step x. `brought` is their sum, `broughtOn` the same with each token counted once for every step still to come.
    return { ...s, from, looked, to, tokens: s.opened.reduce((n, f) => n + f.tokens * f.part, 0), brought: first * fades * ln, broughtOn: first * fades * ((steps + fades) * ln - (to - looked)) }
  })
  const begun = context + start + carried, ended = begun + laid.reduce((n, s) => n + s.steps * kept + s.brought + s.tokens, 0)
  const times = dearer(r.price.above, begun, ended), p = Object.fromEntries(['input', 'read', 'write', 'writeHour', 'output'].map(kind => [kind, r.price[kind] * times / 1e6]))
  const write = p[r.keeps] * r.rewritten, later = p.read / r.perRequest, each = at => write + later * (steps - at), files = []
  const jobs = laid.map(s => {
    for (const f of s.opened) files.push([f.path, f.tokens * f.part * each((s.from + s.looked) / 2), f.part])
    const reading = s.tokens * each((s.from + s.looked) / 2)
    const stepping = s.steps * kept * each((s.from + s.to) / 2) + s.brought * write + s.broughtOn * later + s.steps * r.output * p.output + r.report * p.output / laid.length
    return { reading, stepping, units: reading + stepping }
  })
  const starts = start * (r.cached * p.read + (1 - r.cached) * write) + (start + context) * later * steps + (isNew ? 0 : context * p.read), carrying = carried * each(0), total = of => jobs.reduce((n, j) => n + j[of], 0)
  return { steps, requests, context: ended, starts, carrying, carriedToken: each(0), reading: total('reading') + carrying, stepping: total('stepping'), jobs: jobs.map(j => j.units), files }
}

/** How many times its list price a conversation takes whose requests cost more above so many tokens: its context grows on a straight line. */
function dearer(above, first, last) {
  if (!above || last <= above.prompt) return 1
  const from = Math.max(first, above.prompt), share = last > first ? (last ** 2 - from ** 2) / (last ** 2 - first ** 2) : 1
  return 1 + (above.times - 1) * share
}

// What the drawing does not know, drawn from its own name, so that two crews for one work meet the same luck.

function count(job, draw) {
  const { n = 1, low, high } = job.times ?? {}
  if (draw === null || low == null || high == null) return n
  const z = normal(`times ${job.id} ${draw}`) / 1.2816
  return Math.max(0, n + (z < 0 ? z * (n - low) : z * (high - n)))
}

function normal(name) {
  let h = 2166136261
  for (let i = 0; i < name.length; i++) h = Math.imul(h ^ name.charCodeAt(i), 16777619)
  const next = () => { h = h + 0x6D2B79F5 | 0; let t = Math.imul(h ^ h >>> 15, 1 | h); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296 }
  return Math.sqrt(-2 * Math.log(1 - next())) * Math.cos(2 * Math.PI * next())
}

// The rates, for one model at one effort.

const EFFORTS = ['low', 'medium', 'high', 'xhigh', 'max']

function rate(rates, model, effort) {
  const m = rates.models[model]
  if (!m) throw new Error(`no rates for the model ${model}: ${Object.keys(rates.models).join(', ')} are known`)
  if (!EFFORTS.includes(effort)) throw new Error(`no effort is called ${effort}: ${EFFORTS.join(', ')}`)
  return { ...m, output: m.output[effort], perStep: rates.perStep }
}

/** How many more steps the same work takes at this effort than at the one its steps were counted at. */
const harder = (rates, model, effort, countedAt = 'high') => rates.models[model].moreSteps[effort] / rates.models[model].moreSteps[countedAt]

/** What the whole takes of each account's week. An account on which one of the models has no price has none: the rest alone would say too little. */
function weeks(points, total, rates) {
  const models = Object.entries(points), known = (rates.week ?? []).filter(w => models.every(([model]) => w[model])).map(w => {
    const by = Object.fromEntries(models.map(([model, units]) => [model, units / w[model] / 100])), likely = Object.values(by).reduce((n, x) => n + x, 0)
    return { of: w.of, low: likely * total.low / total.likely, likely, high: likely * total.high / total.likely, by }
  })
  return known.length && total.likely ? known : null
}

// The page: what a Claude reads. Shares of the whole and of a week, and never a unit.

const NOTHING = 'No agent does any of it, so it takes nothing of a week.'

/** What the whole takes of each account's week, as the lines that say it, and how far they stand on this person's own record. */
export function figure(p, rates) {
  if (!p.total.likely) return [NOTHING]
  const out = (p.week ?? []).map(w => `**About ${percent(w.likely)} of a week on ${w.of}**, and in eight cases of ten between ${percent(w.low)} and ${percent(w.high)}.`), names = list => list.join(', ').replace(/, ([^,]*)$/, ' and $1')
  const without = (rates.week ?? []).filter(w => !p.week?.some(k => k.of === w.of)).map(w => w.of)
  if (p.week && rates.halfUntil) out.push(`Usage counts half until ${rates.halfUntil.slice(0, 10)}, and that is in the figure. From then on the same work takes twice the share.`)
  if (!rates.week) out.push("No record of this person's work is at hand, so what a step takes is everybody's figure, and nothing says what share of a week the work is.")
  else if (!rates.week.length) out.push('No Claude account with a week is on record, so nothing says what share of a week the work is.')
  if (!p.week) out.push(`In eight cases of ten it takes between ${(p.total.low / p.total.likely).toFixed(1)} and ${(p.total.high / p.total.likely).toFixed(1)} times what the likely case takes.`)
  if (without.length) out.push(`What it takes of a week on ${names(without)} is not known yet: too little work of its models is on record there, and the share comes as Claude Code does more of it.`)
  for (const m of p.borrowed) {
    const n = rates.models[m].onRecord, are = n ? `${n} of this person's own agents ${n === 1 ? 'is' : 'are'} on record` : "none of this person's own agents is on record yet"
    out.push(`On ${m[0].toUpperCase() + m.slice(1)} this figure is weaker than it will be, and its range is wider for that: ${are}, and until there are ${rates.fewest} a step is taken to cost what it does in public records of other people's agents.`)
  }
  return out
}

export function page(drawing, p, rates) {
  const of = units => percent(units / p.total.likely), k = tokens => `${Math.round(tokens / 1000)} thousand tokens`, out = []
  const agents = Object.values(p.crew).reduce((n, c, i) => n + (drawing.crew.find(x => x.id === Object.keys(p.crew)[i]).by === 'session' ? 0 : c.agents), 0)
  out.push(`# What "${drawing.name}" takes`, '')
  out.push(...figure(p, rates))
  if (!p.total.likely) return out.join('\n')
  out.push('', `${round(agents)} agents. Handling them, which is briefs, waiting awake and reports, is ${of(p.handling)} of it, on the lead's own conversation.`, '', '## Who takes it, largest first', '')
  for (const [id, c] of Object.entries(p.crew).sort((a, b) => b[1].units - a[1].units)) {
    const d = drawing.crew.find(x => x.id === id), who = d.by === 'session' ? 'the lead itself' : d.by === 'program' ? 'a program' : `${round(c.agents)} ${d.model ?? 'opus'} ${c.agents === 1 ? 'agent' : 'agents'} at ${d.effort ?? 'high'}${d.type ? `, ${d.type}` : ''}`
    if (!c.units) { out.push(`- **${id}**, ${who}: nothing. Jobs ${d.jobs.join(', ')}.`); continue }
    const parts = [[c.steps, 'its steps, what they bring back and reading that again'], [c.reading, 'the files it is given or opens'], [c.starts, d.by === 'session' ? 'reading again what the conversation already held' : 'starting, and reading the start again at every request']].sort((a, b) => b[0] - a[0])
    out.push(`- **${id}, ${of(c.units)}**: ${who}, on ${d.jobs.join(', ')}. ${round(c.stepsEach)} ${round(c.stepsEach) === 1 ? 'step' : 'steps'} ${c.agents === 1 ? '' : 'each '}in about ${round(c.requests)} requests, to a conversation of ${k(c.context)}${c.compacted ? `, compacted ${c.compacted === 1 ? 'once' : `${c.compacted} times`} on the way` : ''}. ${parts.map(([u, what]) => `${percent(u / c.units)} is ${what}`).join('; ')}.`)
  }
  out.push('', '## Which job takes it', '', '| Job | Share | How many | Steps of one | What it does |', '|---|---|---|---|---|')
  for (const [id, j] of Object.entries(p.jobs).sort((a, b) => b[1].units - a[1].units)) { const d = drawing.jobs.find(x => x.id === id), t = d.times; out.push(`| ${id} | ${of(j.units)} | ${t?.n ?? 1}${t?.low != null && t?.high != null ? ` (${t.low} to ${t.high})` : ''} | ${d.steps} | ${d.does} |`) }
  const near = path => drawing.root && path.startsWith(drawing.root) ? path.slice(drawing.root.length).replace(/^\//, '') : path
  const shared = p.files.filter(f => f.readers >= 1.5 && f.units / p.total.likely >= 0.005).slice(0, 8)
  if (shared.length) out.push('', '## Files read by several', '', ...shared.map(f => `- ${near(f.path)}: read ${round(f.readers)} times, ${of(f.units)} of the whole.`))
  if (p.notes.length) out.push('', '## What the price could not see', '', ...p.notes.map(n => `- ${n}`))
  return out.join('\n')
}

const round = n => n >= 10 ? Math.round(n) : Math.round(n * 10) / 10
const percent = share => share >= 0.1 ? `${Math.round(share * 100)}%` : share >= 0.0095 ? `${(share * 100).toFixed(1)}%` : share > 0.0005 ? `${(share * 100).toFixed(2)}%` : 'under 0.1%'

/** Two ways of one work on one page: how many times the first the second takes, and each in full. */
export const besidePage = (one, p, other, q, b, rates) => [!p.total.likely || !q.total.likely ? `In ${[[one, p], [other, q]].filter(([, x]) => !x.total.likely).map(([d]) => `"${d.name}"`).join(' and ')} no agent does any of the work, so the two cannot be held against each other by what they take.` : `"${other.name}" takes ${b.likely.toFixed(2)} times what "${one.name}" takes. On the same draws it is between ${b.low.toFixed(2)} and ${b.high.toFixed(2)} times in eight cases of ten, and it takes less in ${Math.round(b.less * 100)} of 100.`, '', page(one, p, rates), '', page(other, q, rates)].join('\n')

/**
 * The files behind a path, a folder or a glob of a drawing, each with its size, for paths that start at `base`. A link is followed only
 * to what lies in `base` or in the folder that is named. A folder that macOS guards is not listed unless `base` lies in it too, and
 * then `false` says that something stands there.
 */
export const sizesIn = base => path => {
  const whole = path.startsWith('~') ? host.home + path.slice(1) : isAbsolute(path) ? path : join(base, path), star = whole.search(/[*?{[]/)
  const tops = [base, star < 0 ? whole : whole.slice(0, whole.lastIndexOf('/', star)) || '/'].map(real), place = guarded(base)
  const enter = at => { const p = real(at), held = guarded(at); return tops.some(top => p === top || p.startsWith(top === '/' ? top : `${top}/`)) && (!held || held === place) }
  const sized = at => { const s = host.stat(at); return !s || s.refused ? [] : s.dir ? [...walk(at, { enter, skip: name => name === '.git' || name === 'node_modules', links: true })].flatMap(p => { const f = host.stat(p); return f && !f.refused && !f.dir ? [{ path: p, chars: f.size }] : [] }) : [{ path: at, chars: s.size }] }
  if (star < 0 && host.stat(whole)?.dir && (isWide(whole) || !enter(whole))) return false
  return (star < 0 ? [whole] : glob(whole, enter)).flatMap(sized)
}
