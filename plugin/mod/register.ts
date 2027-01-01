// QotaFolio's plugin. It gives Claude two tools, adds one sentence to the Agent tool's description, and gives the
// person one command:
//
// - `usage`, whose answer is what the app's `qota usage` prints: what each account has left, or, given the agents of
//   a launch, the share of each Claude account's week that the launch takes;
// - `room`, whose answer is the app's Room: every agent of this session that has not ended, with its model, its
//   effort, its context and what it is doing now;
// - the sentence that asks Claude to pass the plan of a large launch to `usage`;
// - `/deck`, which turns the Deck of the session it is typed in off or on. The app decides, and answers the sentence the
//   person reads. The model is asked nothing.
//
// For the Room, Claude Code's own list of agents says who exists and in what state, and hub.ts reads it before each
// post. The hooks here feed the Room's notes of what only the stream says (room.ts): each agent's phase, its tool's
// caption and its lines. The posts go to the app's socket (hub.ts), with the session's limits and whether its terminal
// pane has the focus. It puts no `tool.call` hook on a tool of Claude Code's: a tool's start and caption come from the
// stream, and its end is the agent's next step. Only the two tools and `/deck` wait for the app, and it writes no file.
//
// The same hooks feed the record of what each turn took (work.ts), which goes in the same posts.

import { ask, hubOf, kick, last, noteFocus, noteLimits, press, retire, type Hub, type Session } from './hub.ts'
import { kindOf, listedOf, word } from './list.ts'
import { launchWords, runQota } from './qota.ts'
import { Room } from './room.ts'
import { costOf } from './spent.ts'
import type { Chunk, Event } from './statement.ts'
import { DESCRIPTION, ROOM_DESCRIPTION, ROOM_TOOL, SENTENCE, TOOL, USAGE_INPUT } from './tools.ts'
import { Work, quietly, type Heard } from './work.ts'

export const VERSION = '1.6.0' // the plugin's version, as .claude-plugin/plugin.json says it

/** The usage tool's text: what `qota usage` printed, or the one sentence that says why there is none. `agents` is
 * the call's input, a launch as Claude sent it. */
export async function usageText($: any, agents?: unknown): Promise<string> {
  // The week this session's account resets, so that the app can say which account the session runs on.
  const week = hub?.limits?.find(l => l.kind === 'seven_day')?.resetsAt
  const env: Record<string, string> = week ? { QOTA_SESSION_WEEK: week } : {}
  const words = { cannot: 'the usage cannot be read', failed: 'QotaFolio could not read the usage', again: 'ask again' }
  const said = await runQota($, 'usage', words, env, launchWords(agents))
  return 'refused' in said ? said.refused : said.out
}

/** This process's Room and its way to the app. Claude Code raises no `session.start` at a `/clear`, so both outlive
 * it, and the posts keep the session's first id. */
let hub: Hub | undefined

/** When this copy of the mod started. Claude Code loads a new copy when the plugin's code changes on disk, and the
 * app takes the posts of the newest copy of a session only. */
const LOADED = Date.now()

/** The engine's state that says whether the terminal pane has the focus. Claude Code 2.1.333 and later say it, and
 * an older build leaves it undefined and raises no change of it. */
const FOCUS = { plugin: 'engine', key: 'focus' } as const

/** The focus as the engine last said it, and how many changes of it the mod has heard, so that a session's start
 * keeps what it reads only when no change came while it read. It outlives a cleared session: the pane is the same. */
const pane: { focus: unknown; heard: number } = { focus: undefined, heard: 0 }

/** What each turn of this process took. It outlives a session that starts again, because a turn says its conversation. */
const work = new Work()

/** Whether `/deck` in this session is the plugin's. Claude Code refuses the name to a plugin when the person has a
 * command or a skill of his own called `deck`, and still hands his `/deck` to the plugin's hook. */
let deckIsOurs = false

/** Gives the person `/deck`. It is `immediate`, so one typed while a turn runs reaches the app at once, and not when the
 * turn ends. A session that refuses it still gets the tools. */
async function registerDeck($: any): Promise<void> {
  try {
    await $.command.register({
      name: 'deck',
      description: "Turn QotaFolio's Deck off or on for this session",
      argumentHint: '[on|off]',
      immediate: true,
    })
    deckIsOurs = true
  } catch {
    deckIsOurs = false
  }
}

/** Takes one event into the Room and posts the Room. A fault in the Room never reaches the session. Returns the
 * calls of the agent's last step that ended with the event. */
function take($: any, e: Event): string[] {
  if (!hub) return []
  try {
    const ended = hub.room.take(e)
    hub.changed = true
    kick($, hub, e.ev === 'complete' || e.ev === 'report' || e.ev === 'failure')
    return ended
  } catch {
    return []
  }
}

/** Takes what a hook heard into the record of turns, in a guard of its own, so that a fault there reaches neither the
 * session nor the Room. A turn whose record begins is asked its conversation, and no hook waits for the answer. */
function hear($: any, e: Heard): void {
  if ('turn' in e && typeof e.turn !== 'string') return
  try {
    if (!work.take(e) || !('turn' in e)) return
    const { turn } = e
    $.session.id().then((id: string) => work.take({ ev: 'conversation', turn, id })).catch(() => {})
  } catch {}
}

/** Starts the Room for a session: the socket's path from the app, and what the session says of itself. The
 * Room of the session before it, in this process, posts no more. */
function start($: any, cwd: string): void {
  if (hub) retire(hub)
  const room = new Room(Date.now())
  room.cwd = cwd
  // What an answer before the session's start already said, such as the interactive start's quota check.
  let early: unknown
  const heard = pane.heard
  const session = (async (): Promise<Session> => {
    const [id, version, home, usage, focus] = await Promise.all([
      $.session.id(),
      $.session.version(),
      $.env.get('HOME'),
      $.session.usage().catch(() => undefined),
      $.state.get(FOCUS).catch(() => undefined),
    ])
    if (pane.heard === heard) pane.focus = focus?.value
    room.home = home ?? ''
    const window = usage?.context?.window
    hear($, { ev: 'cost', dollars: costOf(usage?.cost?.usd) })
    if (typeof window === 'number') take($, { t: Date.now(), ev: 'window', agent: 'main', window })
    early = usage?.rateLimits
    return { id, name: null, cwd, claudeCode: version.version, plugin: VERSION, loaded: LOADED }
  })()
  const started = (hub = hubOf($, room, work, session))
  // Before the first post is made, so that it carries them.
  session.then(() => {
    noteLimits($, started, early)
    noteFocus($, started, pane.focus)
  }, () => {})
  kick($, started)
}

/** Claude Code's list inside an agent's report, which still holds the agent with its whole cost. A headless session's
 * list lets the agent go just after, and the posts then say its end from this entry, so its cost is not one request short. */
async function listedAtReport($: any): Promise<void> {
  const asked = Date.now()
  const list = await $.agent.list().catch(() => null)
  if (!Array.isArray(list)) return
  const agents = listedOf(list, Date.now())
  hear($, { t: asked, ev: 'list', agents })
  take($, { t: asked, ev: 'roster', agents })
}

/** The results of an agent's calls that just ended, from its transcript, folded into their lines. */
async function results($: any, agent: string, ids: string[]): Promise<void> {
  const last = 2 + 2 * ids.length
  const rows = await $.session.messages(agent === 'main' ? { last } : { agentId: agent, last })
  if (!Array.isArray(rows)) return
  const found = new Map<string, { id: string; text: string; isError: boolean }>()
  for (const row of rows) {
    for (const r of [...(row?.toolUses ?? []), ...(row?.toolResults ?? [])]) {
      const id = r?.tool_use_id
      if (ids.includes(id) && typeof r.text === 'string') found.set(id, { id, text: r.text, isError: r.isError === true })
    }
  }
  if (found.size > 0) take($, { t: Date.now(), ev: 'results', agent, results: [...found.values()] })
}

/** Why an agent failed or stopped: no event says it, and its own last transcript row does. It is read before the end
 * is taken, so that the post of the end says it: a headless session's list can let the agent go just after. */
async function failure($: any, agent: string): Promise<void> {
  const rows = await $.session.messages({ agentId: agent, last: 1 })
  const row = Array.isArray(rows) ? rows.at(-1) : undefined
  if (row?.role === 'assistant' && typeof row.text === 'string' && row.text.trim())
    take($, { t: Date.now(), ev: 'failure', agent, text: row.text })
}

/** A chunk of the stream as the Room reads it, or undefined for a kind it does not read. */
function chunkOf(c: any): Chunk | undefined {
  switch (c?.kind) {
    case 'text':
    case 'thinking':
      return { kind: c.kind, index: c.index, text: String(c.text ?? '') }
    case 'tool':
      return { kind: 'tool', index: c.index, id: c.id, name: c.name }
    case 'input':
      return { kind: 'input', index: c.index, json: String(c.json ?? '') }
    case 'stop':
      return { kind: 'stop', usage: c.usage ?? null }
    default:
      return undefined
  }
}

const STATUS = { completed: 'finished', failed: 'failed' } as const

export function register(on: any) {
  on('session.start', async ($: any, e: any, next: any) => {
    // All at once: the session's start waits for its hooks.
    await Promise.all([
      registerDeck($),
      $.tool.register({
        name: 'usage',
        description: DESCRIPTION,
        inputSchema: USAGE_INPUT,
        isReadOnly: true,
        isConcurrencySafe: true,
        searchHint: 'usage limits accounts plan quota left resets forecast launch fit',
      }),
      $.tool.register({
        name: 'room',
        description: ROOM_DESCRIPTION,
        inputSchema: {
          type: 'object',
          properties: {
            agent: { type: 'string', description: "One agent's number or name, from the list. Leave it out for the whole room." },
          },
        },
        isReadOnly: true,
        isConcurrencySafe: true,
        searchHint: 'room agents subagents teammates doing status progress context model effort',
      }),
    ])
    start($, String(e?.cwd ?? ''))
    return next(e)
  })

  // The account's limits, from each answer's headers: one hook, no request of the plugin's own.
  on('session.measure', async ($: any, e: any, next: any) => {
    if (hub) noteLimits($, hub, e.rateLimits)
    return next(e)
  })

  // The pane takes or leaves the focus. The engine raises this once the change has landed, to each mod apart.
  on('state.set', { plugin: 'engine', key: 'focus' }, async ($: any, e: any, next: any) => {
    pane.focus = e?.value
    pane.heard++
    if (hub) noteFocus($, hub, pane.focus)
    return next(e)
  })

  on('tool.call', { tool: TOOL }, async ($: any, e: any) => ({ result: await usageText($, e?.agents) }))

  on('tool.call', { tool: ROOM_TOOL }, async ($: any, e: any) => {
    const agent = typeof e?.agent === 'string' || typeof e?.agent === 'number' ? String(e.agent).trim() : ''
    return { result: await ask($, hub, agent || undefined) }
  })

  // What a person types after `/deck` goes to the app, and the app's sentence is for him. Claude Code keeps the line he
  // typed in the transcript, as it keeps every command's. The sentence stays out of it, but for a /deck typed while a
  // turn runs, where 2.1.332 and 2.1.358 both keep it.
  on('command.run', { command: 'deck' }, async ($: any, e: any, next: any) =>
    deckIsOurs ? { text: await press($, hub, String(e?.args ?? '')), isTextDisplayOnly: true } : next(e),
  )

  // Appended on the way out, so it lands on whatever text the engine and the mods beneath wrote.
  on('tool.describe', { tool: 'Agent' }, async ($: any, e: any, next: any) => {
    const described = await next(e)
    const before = described.description ? `${described.description}\n\n` : ''
    return { ...described, description: before + SENTENCE }
  })

  // An agent's place in the Room, beside its parent. Its brief passes as it was written. Before the spawn comes back, a new
  // agent's turn has begun, and Claude Code's list can hold a resumed one with its whole past cost: so the record of turns
  // reads the parent's count, and marks a resume, first.
  on('agent.spawn', async ($: any, e: any, next: any) => {
    const parent: string = e.parentAgentId ?? 'main'
    const begun = quietly(() => work.begun(parent), null)
    if (typeof e.resume?.agentId === 'string') hear($, { ev: 'resume', agent: e.resume.agentId })
    const started = await next(e)
    const id = started?.agentId
    if (typeof id !== 'string') return started
    const t = Date.now()
    if (e.resume?.agentId) take($, { t, ev: 'resume', agent: e.resume.agentId, text: String(e.prompt ?? '') })
    else {
      const kind = kindOf(started.teammateId, id)
      const flow = e.workflow
      hear($, {
        ev: 'launch', agent: id, kind: flow ? 'workflow' : kind, parent, type: e.subagentType ?? null, workflow: flow?.runId || null,
        background: flow ? null : (e.background ?? null), begun,
        // A launch that no tool call made is a command that runs as a fork: its text is what a person typed.
        briefChars: e.tool_use_id ? String(e.prompt ?? '').length : null,
      })
      take($, {
        t,
        ev: 'spawn',
        agent: id,
        parent,
        kind,
        name: e.name ?? null,
        description: e.description ?? null,
        type: e.subagentType ?? null,
        brief: String(e.prompt ?? ''),
      })
    }
    return started
  })

  // What the main loop is asked. An agent's brief comes with its spawn. A teammate's message comes in its
  // envelope: to a lead after session.receive told it, which the Room takes once, and to a pane as its brief.
  on('turn.start', async ($: any, e: any, next: any) => {
    const text = String(e.text ?? '')
    hear($, { t: Date.now(), ev: 'start', turn: e.turnId, agent: e.agentId ?? 'main', text })
    const mate = /<teammate-message\b[^>]*\bteammate_id="([^"]+)"[^>]*>([\s\S]*?)<\/teammate-message>/.exec(text)
    if (e.agentId !== undefined) return next(e)
    if (mate) take($, { t: Date.now(), ev: 'receive', agent: 'main', from: mate[1]!, text: mate[2]!.trim() })
    else take($, { t: Date.now(), ev: 'turn', agent: 'main', text })
    return next(e)
  })

  // The stream: each chunk to the Room, then on unchanged. The work per chunk is small and in memory.
  // The step's model and effort are as the mods loaded before this plugin left them: a mod that sets a
  // request's effort shows in the Room only when it loads first, as when `CLAUDE_CODE_PLUGIN_DIRS`
  // lists it before this plugin.
  on('turn.step', async function* ($: any, e: any, next: any) {
    const agent: string = e.agentId ?? 'main'
    const model = String(e.model ?? ''), effort = word(e.effort)
    hear($, { t: Date.now(), ev: 'step', turn: e.turnId, agent, index: e.index })
    const ended = take($, { t: Date.now(), ev: 'step', agent, model, effort })
    if (ended.length > 0) results($, agent, ended).catch(() => {})
    // A request's tokens come once, with its stop, or with the step's own answer when no stop said them: a stream that
    // broke is asked again without streaming, and that answer comes whole.
    let counted = false
    const answered = (usage: any) => {
      if (!usage || counted) return
      counted = true
      hear($, { t: Date.now(), ev: 'answer', turn: e.turnId, model, effort, usage })
    }
    const stream = next(e)
    let item = await stream.next()
    while (!item.done) {
      const chunk = chunkOf(item.value)
      if (chunk?.kind === 'stop') answered(chunk.usage)
      if (chunk) take($, { t: Date.now(), ev: 'chunk', agent, chunk })
      yield item.value
      item = await stream.next()
    }
    answered(item.value?.usage)
    // Only the whole answer lists the calls for certain: a stream that broke can have begun one that is asked for again.
    const calls = item.value?.toolUses
    if (Array.isArray(calls)) hear($, { ev: 'calls', turn: e.turnId, calls: calls.length })
    return item.value
  })

  on('turn.complete', async ($: any, e: any, next: any) => {
    const agent: string = e.agentId ?? 'main'
    hear($, { t: Date.now(), ev: 'end', turn: e.turnId, reason: word(e.reason), answerChars: String(e.answer ?? '').length })
    const ended = take($, { t: Date.now(), ev: 'complete', agent })
    if (ended.length > 0) results($, agent, ended).catch(() => {})
    return next(e)
  })

  on('agent.report', async ($: any, e: any, next: any) => {
    const status = STATUS[e.status as keyof typeof STATUS] ?? 'stopped'
    if (status !== 'finished') await failure($, e.agentId).catch(() => {})
    await listedAtReport($)
    take($, { t: Date.now(), ev: 'report', agent: e.agentId, status, text: String(e.text ?? '') })
    return next(e)
  })

  on('session.receive', async ($: any, e: any, next: any) => {
    const from = e.origin?.teammate ?? e.origin?.plugin ?? e.origin?.kind ?? 'unknown'
    take($, { t: Date.now(), ev: 'receive', agent: e.agentId ?? 'main', from: String(from), text: String(e.text ?? '') })
    return next(e)
  })

  on('session.compact', async ($: any, e: any, next: any) => {
    const agent: string = e.agentId ?? 'main'
    if (e.trigger === 'precompute') return next(e)
    take($, { t: Date.now(), ev: 'compacting', agent })
    const done = await next(e)
    take($, {
      t: Date.now(),
      ev: 'compacted',
      agent,
      skipped: done?.skip !== undefined,
      ...numbers({ before: done?.tokensBefore, after: done?.tokensAfter }),
    })
    return done
  })

  // The session ends: a `-p` run that is done, an exit, a /clear or a resume. Its last turn's dollars come into the
  // session's cost as the run ends, so one last post carries them, before Claude Code's own end step swaps or exits.
  on('session.end', async ($: any, e: any, next: any) => {
    if (hub) await last($, hub).catch(() => {})
    return next(e)
  })
}

const numbers = (o: Record<string, unknown>): Record<string, number> =>
  Object.fromEntries(Object.entries(o).filter((kv): kv is [string, number] => typeof kv[1] === 'number'))
