// Lays a drawing over the account it will run on: what runs when, where the five-hour window or the week runs out, and what then
// stands half done. A work is not only as large as it is: it is cut wherever its account stops, and a cut in the wrong place
// means reading everything in again. No other instrument can see this, because no other knows the work and the account.
//
//   room(drawing, price, account)
//
// account: SHAPES.md, section 7. `left` is in percent of that limit, and `perWeek` how many points of it go with one point of the week
// price:   what price.mjs gives, whose crew lines hold units, steps and the lead's handling of them, and whose week says how much
//          of a week the whole takes, and each model of it
const HOUR = 3600e3, STEP = { low: 7, medium: 8, high: 10, xhigh: 13, max: 16 }   // seconds of one step. A judgment: no public figure with a sample is known
const clock = (t, now) => { const d = new Date(t), same = d.toDateString() === new Date(now).toDateString(); return `${same ? '' : d.toLocaleDateString('en-GB', { weekday: 'short' }) + ' '}${d.toTimeString().slice(0, 5)}` }

/**
 * When each job of each line runs: a sitting starts when the line's job before it is done, when the lines it comes after are, and
 * when whoever makes what it needs is. By jobs and not by lines, because one seat builds, waits for its readers and goes on.
 */
export function lay(d, now, price) {
  const jobs = new Map((d.jobs ?? []).map(j => [j.id, j])), rows = [], ofLine = new Map(), ofJob = new Map(), at = new Map(), settled = id => (d.open ?? []).find(o => o.id === id)?.settledBy ?? id
  const hands = id => (d.crew ?? []).filter(c => c.jobs?.includes(id)).reduce((n, c) => n + (c.count ?? 1), 0) || 1
  for (const c of d.crew ?? []) {
    const mine = (c.jobs ?? []).map(id => ({ id: `${c.id} ${id}`, line: c.id, job: id, steps: (jobs.get(id)?.steps ?? 0) * (jobs.get(id)?.times?.n ?? 1) / hands(id) })), all = mine.reduce((n, r) => n + r.steps, 0), p = price?.crew?.[c.id], turned = p?.stepsEach && all ? p.stepsEach / all : 1   // steps are drawn as at high, and the price turned them to the line's effort
    mine.forEach((r, i) => Object.assign(r, { share: all ? r.steps / all : 1 / mine.length, last: mine[i - 1]?.id, after: c.after ?? [], took: c.by === 'program' ? 60e3 : Math.max(60e3, r.steps * turned * (STEP[p?.effort ?? c.effort] ?? STEP.high) * 1e3) }))
    rows.push(...mine); ofLine.set(c.id, mine); for (const r of mine) ofJob.set(r.job, [...ofJob.get(r.job) ?? [], r])
  }
  const byId = new Map(rows.map(r => [r.id, r]))
  for (const r of rows) r.waits = [...new Set([...(r.last ? [r.last] : r.after.flatMap(x => (ofLine.get(x) ?? []).map(y => y.id))), ...(jobs.get(r.job)?.needs ?? []).flatMap(x => (ofJob.get(settled(x)) ?? []).map(y => y.id))])].filter(x => x !== r.id && byId.get(x).job !== r.job)
  const end = (r, above) => {
    if (at.has(r.id)) return at.get(r.id)
    if (above.has(r.id)) return now   // a ring: `order` names it
    const on = new Set([...above, r.id]); r.from = Math.max(now, ...r.waits.map(x => end(byId.get(x), on))); r.to = r.from + r.took; at.set(r.id, r.to); return r.to
  }
  for (const r of rows) end(r, new Set())
  return rows.sort((a, b) => a.from - b.from || a.to - b.to)
}

export function room(d, price, account) {
  const now = account.now ?? Date.now(), rows = lay(d, now, price), plan = price.week?.find(w => w.of === account.name), window = account.session?.perWeek ? account.session : null
  if (!price.total.likely) return { rows, says: ['No agent does any of it, so no limit of the account stands in its way.'] }
  if (!plan) return { rows, says: ['What this work takes of a week is not known yet for the account of this session, so nothing says where it runs out.'] }
  const points = 100 * plan.likely, unit = points / price.total.likely, says = [], units = id => { const r = rows.find(x => x.id === id); const c = price.crew?.[r.line]; return ((c?.units ?? 0) + (c?.handling ?? 0)) * r.share }
  const does = id => { const r = rows.find(x => x.id === id); return `${r.line} (${d.jobs.find(j => j.id === r.job)?.does ?? r.job})` }
  // The window, minute by minute: each line takes its units evenly over the time it runs, and a full window holds everything until it opens again.
  const left = new Map(rows.map(r => [r.id, units(r.id) * unit])), need = new Map(rows.map(r => [r.id, r.to - r.from])), ends = new Map(), started = new Map(), stops = [], MIN = 60e3
  const rank = new Map(rows.map((r, i) => [r.id, i])), before = new Map(rows.map(r => [r.id, r.waits.filter(x => rank.get(x) < rank.get(r.id))]))
  const perMin = new Map(rows.map(r => [r.id, left.get(r.id) / Math.max(1, need.get(r.id) / MIN)]))
  let t = now, s = window ? window.left : Infinity, opens = window ? +new Date(window.resets) : Infinity, w = account.week.left, weekOpens = +new Date(account.week.resets)
  for (let i = 0; i < 60000 && ends.size < rows.length; i++) {
    if (t >= opens) { s = 100; while (opens <= t) opens += 5 * HOUR }
    if (t >= weekOpens) { w = 100; weekOpens += 7 * 24 * HOUR }
    const on = rows.filter(r => !ends.has(r.id) && before.get(r.id).every(x => ends.has(x)))
    if (s <= 0 || w <= 0) { const until = w <= 0 ? weekOpens : opens; stops.push({ at: t, until, of: w <= 0 ? 'week' : 'window', half: on.filter(r => started.has(r.id)).map(r => r.id), next: on.filter(r => !started.has(r.id)).map(r => r.id) }); t = until; continue }
    // A minute that would take more than is left ends where the limit does.
    const takes = on.map(r => Math.min(perMin.get(r.id), left.get(r.id))), all = takes.reduce((n, p) => n + p, 0), part = all ? Math.min(1, w / all, window ? s / (all * window.perWeek) : 1) : 1
    on.forEach((r, k) => { if (!started.has(r.id)) started.set(r.id, t); left.set(r.id, left.get(r.id) - takes[k] * part); if (left.get(r.id) <= 1e-9) ends.set(r.id, t + MIN * part) })
    w -= all * part; if (window) s -= all * part * window.perWeek
    if (part < 1) { if (w < 1e-9) w = 0; if (s < 1e-9) s = 0 }
    t += MIN * part
  }
  const over = Math.max(...ends.values())
  says.push(ends.size < rows.length ? `Started ${clock(now, now)}, it is not over in the weeks that were looked at.` : `Started ${clock(now, now)}, with agents at work without a pause, it is over about ${clock(over, now)}.`)
  for (const x of stops.slice(0, 6)) says.push(`The ${x.of === 'week' ? 'week' : 'five-hour window'} is used up about ${clock(x.at, now)} and opens again ${clock(x.until, now)}.${x.half.length ? ` Half done then: ${x.half.slice(0, 4).map(does).join('; ')}${x.half.length > 4 ? ` and ${x.half.length - 4} more` : ''}.` : ''}`)
  // The limit that one model has for itself.
  const own = account.own, needs = own ? 100 * (plan.by?.[own.model] ?? 0) * own.perWeek : 0, isShort = needs > (own?.left ?? 0)
  if (isShort) {
    const on = (d.crew ?? []).filter(c => price.crew?.[c.id]?.model === own.model).map(c => c.id), name = own.model[0].toUpperCase() + own.model.slice(1)
    says.push(`${name} has a week of its own, with ${Math.round(own.left)}% left, and this work would need about ${Math.round(needs)}% of it${on.length ? `, for ${on.slice(0, 6).join(', ')}${on.length > 6 ? ` and ${on.length - 6} more` : ''}` : ', for the briefs and reports of the lead'}.`)
  }
  if (!stops.length && !isShort) says.push('It runs into no limit of the account on the way.')
  if (account.session && !window) says.push(`The five-hour window has ${account.session.left}% left, and what the work takes of it is not known yet.`)
  return { rows: rows.map(r => ({ ...r, from: started.get(r.id), to: ends.get(r.id) })), stops, over, says }
}
