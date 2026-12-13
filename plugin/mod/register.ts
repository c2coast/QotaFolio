// QotaFolio's plugin. It gives Claude two tools and adds one sentence to the Agent tool's description:
//
// - `usage`, whose answer is what the app's `qota usage` prints;
// - `room`, whose answer is the app's Room: every agent of this session that has not ended, with its model, its
//   effort, its context and what it is doing now;
// - the sentence that asks Claude to read `usage` before it launches agents.
//
// For the Room, Claude Code's own list of agents says who exists and in what state, and hub.ts reads it before each
// post. The hooks here feed the Room's notes of what only the stream says (room.ts): each agent's phase, its tool's
// caption and its lines. The posts go to the app's socket (hub.ts), with the session's limits and whether its terminal
// pane has the focus. It puts no `tool.call` hook on a tool of Claude Code's: a tool's start and caption come from the
// stream, and its end is the agent's next step. No hook waits for the app, and it writes no file.

import { ask, hubOf, kick, kindOf, last, listedOf, noteFocus, noteLimits, retire, word, type Hub, type Session } from './hub.ts'
import { NOT_INSTALLED, runQota } from './qota.ts'
import { Room } from './room.ts'
import type { Chunk, Event } from './statement.ts'

export const VERSION = '1.3.0' // the plugin's version, as .claude-plugin/plugin.json says it

export const SENTENCE =
  "Before you launch two or more agents, call the `usage` tool first. It shows how much each of the user's accounts has left, and a launch that does not fit stops at the limit."

export const DESCRIPTION =
  "Shows how much usage each of the user's AI accounts has left, from the QotaFolio app: each limit's " +
  'percent used, when it resets, the forecast, and how old the reading is. Read it before work that ' +
  'will spend a lot, such as launching several agents, and when the user asks which account has room.'

export const ROOM_DESCRIPTION =
  'Shows every agent of this session that has not ended, its own agents and theirs too, with each one’s model, ' +
  'effort, how full its context is and what it is doing now; give an agent’s number or name to read its latest ' +
  'lines. Read it before you ask the user what your agents are doing, and before ' +
  'you wait on one, because the agents you launched cannot tell you while they work and this can.'

export const TOOL = 'mcp__qotafolio__usage'
export const ROOM_TOOL = 'mcp__qotafolio__room'

/** The usage tool's text: what `qota usage` printed, or the one sentence that says why there is none. */
export async function usageText($: any): Promise<string> {
  // The week this session's account resets, so that the app can say which account the session runs on.
  const week = hub?.limits?.find(l => l.kind === 'seven_day')?.resetsAt
  const said = await runQota($, 'usage', { what: 'the usage', failed: 'QotaFolio could not read the usage' }, week ? { QOTA_SESSION_WEEK: week } : {})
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
    if (typeof window === 'number') take($, { t: Date.now(), ev: 'window', agent: 'main', window })
    early = usage?.rateLimits
    return { id, name: null, cwd, claudeCode: version.version, plugin: VERSION, loaded: LOADED }
  })()
  const started = (hub = hubOf($, room, session))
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
  if (Array.isArray(list)) take($, { t: asked, ev: 'roster', agents: listedOf(list, Date.now()) })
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
    // Both at once: the session's start waits for its hooks.
    await Promise.all([
      $.tool.register({
        name: 'usage',
        description: DESCRIPTION,
        inputSchema: { type: 'object', properties: {} },
        isReadOnly: true,
        isConcurrencySafe: true,
        searchHint: 'usage limits accounts plan quota left resets forecast',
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

  on('tool.call', { tool: TOOL }, async ($: any) => ({ result: await usageText($) }))

  on('tool.call', { tool: ROOM_TOOL }, async ($: any, e: any) => {
    const agent = typeof e?.agent === 'string' || typeof e?.agent === 'number' ? String(e.agent).trim() : ''
    return { result: hub ? await ask($, hub, agent || undefined) : NOT_INSTALLED }
  })

  // Appended on the way out, so it lands on whatever text the engine and the mods beneath wrote.
  on('tool.describe', { tool: 'Agent' }, async ($: any, e: any, next: any) => {
    const described = await next(e)
    const before = described.description ? `${described.description}\n\n` : ''
    return { ...described, description: before + SENTENCE }
  })

  // An agent's place in the Room, beside its parent. Its brief passes as it was written.
  on('agent.spawn', async ($: any, e: any, next: any) => {
    const started = await next(e)
    const id = started?.agentId
    if (typeof id !== 'string') return started
    const t = Date.now()
    if (e.resume?.agentId) take($, { t, ev: 'resume', agent: e.resume.agentId, text: String(e.prompt ?? '') })
    else {
      const kind = kindOf(started.teammateId, id)
      take($, {
        t,
        ev: 'spawn',
        agent: id,
        parent: e.parentAgentId ?? 'main',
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
    const ended = take($, { t: Date.now(), ev: 'step', agent, model: String(e.model ?? ''), effort: word(e.effort) })
    if (ended.length > 0) results($, agent, ended).catch(() => {})
    const stream = next(e)
    let item = await stream.next()
    while (!item.done) {
      const chunk = chunkOf(item.value)
      if (chunk) take($, { t: Date.now(), ev: 'chunk', agent, chunk })
      yield item.value
      item = await stream.next()
    }
    return item.value
  })

  on('turn.complete', async ($: any, e: any, next: any) => {
    const agent: string = e.agentId ?? 'main'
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
