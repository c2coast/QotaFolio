/**
 * Makes the table of rates that `price.mjs` prices with: for each model and effort, what an agent's conversation starts on, what
 * a step brings back and leaves in it, and what a step writes. It holds nothing of any work.
 *
 *   standard()                       everybody's, from `vendor/`: the public book of rates, the price list, Anthropic's effort
 *                                    curves. `tools/gen` writes it to rates-default.json
 *   fromRecord(agents, until)        one person's own, from his own agents
 *
 * One ended agent is: model, effort, type, ended, requests, steps (its tool calls), start and last (the tokens of its first and
 * last context), cached (the share of the start that was read and not written), written5m, written1h, output, lastOutput and brief
 * (the characters it was sent out with).
 */
import { host } from './host.mjs'
import { PER_CHAR, PER_CHAR_OPENED } from './tokens.mjs'

const here = name => JSON.parse(host.own(name))
const LIST = here('vendor/prices/prices.json'), EFFORTS = ['low', 'medium', 'high', 'xhigh', 'max'], FAMILIES = ['fable', 'opus', 'sonnet', 'haiku']
const sum = (list, of) => list.reduce((n, x) => n + of(x), 0), priceOf = name => { const { input, read, write, writeHour, output, above } = LIST.models[name]; return { input, read, write, writeHour, output, ...(above && { above: { prompt: above.prompt, times: above.input / input } }) } }

/**
 * What holds for everybody, whoever's rates stand beside it.
 *   tokensPerChar  what a character of an opened file counts, with its line numbers (tokens.mjs)
 *   perStep        what a tool call leaves in the conversation beyond what was written and what came back: 15 to 20, measured in
 *                  Claude Code on 1 January 2027, in four bare sessions of Opus and Sonnet 5.6 on made-up files
 *   longestRead    the most that one opening of a file brings, which is the limit of Claude Code's own Read
 *   picture        one look at a picture, whose size nobody reads here. A judgment: by Anthropic's rule a full screen of 1920 by 1080
 *                  is 2,691 and a square of 1,000 is 1,296
 *   holds          where a conversation is compacted when nothing is set: code.claude.com/docs/en/model-config, 1 January 2027.
 *                  It follows a person's setting, so the one who asks can say his own
 *   compacted      what it goes on with then. A judgment: a start, a summary, and the skills that come back
 */
const COMMON = { tokensPerChar: PER_CHAR_OPENED, perStep: 20, longestRead: 25000, picture: 2000, holds: 367000, compacted: 60000 }

/** How much more is written at a step, against medium: what the public runs of one task at two efforts wrote, over the requests they made. */
const WRITES = { low: 0.85, medium: 1, high: 1.2, xhigh: 1.5, max: 1.9 }

/**
 * How many times the steps the same work takes at each effort, against medium. Anthropic publishes what a task costs at each
 * effort. A step at a higher effort writes more, which is known, and the rest of the rise is more steps. Over the lengths agents
 * run to, a conversation's cost grows about as its steps do: the start holds it back as much as the reading again drives it on.
 * Writing is taken for 0.35 of an agent's price, a judgment that the rates of `standard` give back at 20 to 60 steps.
 */
const CURVES = { opus: 'opus56', sonnet: 'sonnet56', fable: 'fable52', haiku: 'haiku55' }, WRITTEN_SHARE = 0.35
function moreSteps(family) {
  const rows = here('vendor/rates/effort.json').anthropic_cost_by_effort.filter(r => r.series === CURVES[family]), cost = (b, e) => Number(rows.find(r => r.benchmark === b && short(r.effort) === e)?.cost_usd_per_task)
  return Object.fromEntries(EFFORTS.map(e => {
    const ratios = [...new Set(rows.map(r => r.benchmark))].map(b => cost(b, e) / cost(b, 'medium')).filter(r => r > 0)
    const times = ratios.length ? Math.exp(sum(ratios, Math.log) / ratios.length) : 1
    return [e, two(times / (1 + WRITTEN_SHARE * (WRITES[e] - 1)))]
  }))
}
const short = effort => ({ med: 'medium', 'extra high': 'xhigh', 'x-high': 'xhigh' })[effort.toLowerCase()] ?? effort.toLowerCase(), two = x => Number(x.toPrecision(3))

/** What an agent's steps brought back, in tokens: what its context grew by, less what it wrote on the way and what the calls themselves leave. */
const broughtBack = a => Math.max(0, a.last - a.start - (a.output - a.lastOutput) - a.steps * COMMON.perStep)

/** What the steps of these agents bring back: `first` tokens at the first step, and half of it at step `fades`. */
function backOf(agents) {
  let best = null
  for (let fades = 10; fades <= 640; fades *= 1.25) {
    const shape = a => fades * Math.log(1 + a.steps / fades), first = sum(agents, broughtBack) / sum(agents, shape)
    const miss = sum(agents, a => (broughtBack(a) - first * shape(a)) ** 2 / (first * shape(a)))
    if (!best || miss < best.miss) best = { miss, first: Math.round(first), fades: Math.round(fades) }
  }
  return { first: best.first, fades: best.fades }
}

/** One model's rates from its own agents. An effort with few agents leans on the others, turned to it by `WRITES`. */
function learned(family, agents, model) {
  const starting = a => a.start - a.brief * PER_CHAR, told = a => Math.max(0, a.output - a.lastOutput), report = sum(agents, a => a.lastOutput) / agents.length
  const atMedium = sum(agents, told) / sum(agents, a => a.steps * WRITES[a.effort]), lean = 10 * sum(agents, a => a.steps) / agents.length
  const output = Object.fromEntries(EFFORTS.map(e => { const own = agents.filter(a => a.effort === e); return [e, Math.round((sum(own, told) + lean * atMedium * WRITES[e]) / (sum(own, a => a.steps) + lean))] }))
  const hour = sum(agents, a => a.written1h), five = sum(agents, a => a.written5m)
  return {
    model, agents: agents.length, price: priceOf(model), keeps: hour > five ? 'writeHour' : 'write',
    start: Math.round(sum(agents, starting) / agents.length), cached: two(sum(agents, a => a.cached) / agents.length),
    rewritten: two(Math.max(1, sum(agents, a => a.written5m + a.written1h) / sum(agents, a => a.last - a.cached * a.start))),
    perRequest: two(sum(agents, a => a.steps) / Math.max(1, sum(agents, a => a.requests - 1))),
    back: backOf(agents.filter(a => a.steps)), output, report: Math.round(report), moreSteps: moreSteps(family)
  }
}

/** An agent that wrote over three times what its last context explains was compacted on the way, and ended above its start again. Its start and its end do not say what its steps brought back. */
const wasCompacted = a => a.written5m + a.written1h > 3 * (a.last - a.cached * a.start)

/** A person's rates: each family by its newest model that has a list price and enough agents, and by its latest 400. A family with too few keeps everybody's, and has no `agents` but `onRecord`, how many there are of the model that has the most, and `fewest` says how many it takes. */
export function fromRecord(rows, until = Infinity, latest = 400, fewest = 30) {
  const past = rows.filter(a => a.ended < until && a.steps && EFFORTS.includes(a.effort) && !wasCompacted(a)).sort((a, b) => a.ended - b.ended), models = {}, types = {}, base = here('rates-default.json')
  for (const family of FAMILIES) {
    const of = past.filter(a => a.model.startsWith(family) && LIST.models[a.model]), many = m => of.filter(a => a.model === m).length, its = [...new Set(of.map(a => a.model))].sort().reverse(), newest = its.find(m => many(m) >= fewest)
    models[family] = newest ? learned(family, of.filter(a => a.model === newest).slice(-latest), newest) : { ...base.models[family], onRecord: Math.max(0, ...its.map(many)) }
  }
  const recent = past.slice(-1500)
  for (const type of new Set(recent.map(a => a.type))) {
    const own = recent.filter(a => a.type === type)
    if (own.length >= 10 && type !== 'general-purpose') types[type] = { start: Math.round(sum(own, a => a.start - a.brief * PER_CHAR) / own.length) }
  }
  return { ...COMMON, fewest, models, types }
}

/**
 * Everybody's rates. The public book has subagents of the 5.5 models with what each request added early and late, and two tool
 * calls to a request. The 5.6 models take its shape, because Anthropic's own charts give one family one curve, at their own price.
 * The share of a start that is cached and the whole of `lead`, how a session handles its agents, are judgments: no public figure is
 * known. `spread` is how wide a figure is drawn, as the deviation of its logarithm. `own` and `public` are of a whole work, for a
 * model with the person's own rates and for one with these, and `job` is of each job beside the others. The two widths are set by
 * public agents, where a figure made from the briefs alone is off by 1.46 times and one made from a stranger's rates by 1.67.
 */
export function standard() {
  const model = (family, start, output) => ({
    model: LIST.newest[family], price: priceOf(LIST.newest[family]), keeps: 'write', start, cached: 0.25, rewritten: 1, perRequest: 2, back: { first: 2800, fades: 20 },
    output: Object.fromEntries(EFFORTS.map(e => [e, Math.round(output * WRITES[e])])), report: 2000, moreSteps: moreSteps(family)
  })
  return {
    of: 'public records of agents, and no person', ...COMMON,
    models: { fable: model('fable', 30000, 550), opus: model('opus', 30000, 450), sonnet: model('sonnet', 30000, 500), haiku: model('haiku', 20000, 500) }, types: {},
    lead: { model: 'opus', effort: 'high', context: 120000, requestsEach: 4, mostAwake: 4, written: 2000, output: 900, brief: 900, report: 1500, keeps: 'writeHour' },
    week: null, halfUntil: null, spread: { own: 0.5, public: 0.7, job: 0.5 }
  }
}
