// The app's hub, over its Unix socket: the posts that tell it the whole Room of this session, protocol 2, and the two
// things a session asks it, the `room` tool's question and what a person typed after `/deck`. Before each post the mod
// reads Claude Code's own list of agents and hands it to the Room, so each post names the main loop and every agent in
// that list. Every call is spelled `$.noun.call(...)`, as Claude Code's loader requires, and every request carries a
// timeout, so a paused app never holds a turn or the session's exit.

import { notInstalled, runQota, type Words } from './qota.ts'
import type { Room } from './room.ts'
import { costOf, spentOf } from './spent.ts'
import type { Listed, Statement } from './statement.ts'

export const POST_MS = 300 // a post's wait: a paused app holds every exit for its timeout
export const ASK_MS = 3000 // a question's wait
const GAP_MS = 100 // posts at most ten times a second; what changes meanwhile goes in the next
const AFTER_FAILURE_MS = 1000 // a post that failed is tried again a second later, at the earliest
// While an agent of the list is at work, a post goes at least this often. Claude Code's list says an agent's end only
// just after the `agent.report` hook, which no later hook tells the mod, so the next post says it.
export const TICK_MS = 1000
// With no socket's path, as in a session that began before QotaFolio was first opened, a change asks `qota socket`
// again once this long has passed since it last asked. An app that answers 410 is asked again the same way. The room
// tool and `/deck` ask at each call.
export const ASK_AGAIN_MS = 30_000

const TOO_LATE = `QotaFolio did not answer within ${ASK_MS / 1000} seconds.`
/** The words of a question, with the sentence for an app too old to know it and the one for an app that answers late. */
type Asking = Words & { outdated: string; late: string }
const ROOM: Asking = {
  cannot: 'the room cannot be read',
  failed: 'QotaFolio could not read the room',
  again: 'ask again',
  outdated: 'QotaFolio is older than this plugin and must be updated before the room can be read.',
  late: TOO_LATE,
}
// The plugin lies in the app's own bundle, so for a person the older app is one that still runs after a newer one took
// its place on the disk.
const DECK: Asking = {
  cannot: 'the Deck cannot be turned off or on',
  failed: 'QotaFolio could not turn the Deck off or on',
  again: 'type /deck again',
  outdated: 'QotaFolio is older than its plugin and does not know /deck. Quit QotaFolio and open it again, or update it, then type /deck again.',
  // The app may take a press it answers late, and a second /deck would then turn the Deck back.
  late: `${TOO_LATE} Look at the Deck before you type /deck again.`,
}

/** What a session says of itself in each post. `loaded` is when this copy of the mod started: after Claude Code loads
 * the plugin again, the app takes the posts of the newest copy only. */
export type Session = {
  id: string
  name: string | null
  cwd: string
  claudeCode: string
  plugin: string
  loaded: number
}

type Socket = { path: string } | { refused: string }

/** One of the account's limits as Claude Code last read it from an answer's headers: its kind, such as
 * `five_hour` or `seven_day`, and when it resets, as Claude Code writes it (ISO 8601). */
export type Limit = { kind: string; resetsAt: string }

/** The limits in what `$.session.usage()` or `session.measure` gives, or none. */
export function limitsOf(rateLimits: unknown): Limit[] {
  if (!Array.isArray(rateLimits)) return []
  return rateLimits
    .filter(r => typeof r?.kind === 'string' && typeof r?.resetsAt === 'string' && inTheApp(r.resetsAt))
    .map(r => ({ kind: r.kind, resetsAt: new Date(r.resetsAt).toISOString() }))
}

/** The app refuses a whole post for a reset it cannot read: only a time from 1970 to the year 2100 goes. */
function inTheApp(resetsAt: string): boolean {
  const ms = new Date(resetsAt).getTime()
  return ms >= 0 && ms <= LATEST
}

const LATEST = 4_102_444_800_000 // 1 January 2100, the latest time the app reads

/** Holds the session's limits and posts them when they change. An answer that carries none, such as an
 * error's, keeps the last ones. */
export function noteLimits($: any, hub: Hub, rateLimits: unknown): void {
  if (!holdLimits(hub, rateLimits)) return
  hub.changed = true
  kick($, hub)
}

/** Keeps the limits that `rateLimits` holds, and says whether they changed. An empty list keeps the last ones. */
function holdLimits(hub: Hub, rateLimits: unknown): boolean {
  const limits = limitsOf(rateLimits)
  if (limits.length === 0 || JSON.stringify(limits) === JSON.stringify(hub.limits)) return false
  hub.limits = limits
  return true
}

/** Whether the session's terminal pane has the focus, as Claude Code says it: the engine's state `focus`. */
export type Focus = 'focused' | 'blurred'

/** Holds the pane's focus and posts it when it changes. `unknown`, and a build that says nothing, leave it out of
 * the posts, and the app reads the session's focus as unknown. */
export function noteFocus($: any, hub: Hub, said: unknown): void {
  const focus = said === 'focused' || said === 'blurred' ? said : null
  if (focus === hub.focus) return
  hub.focus = focus
  hub.changed = true
  kick($, hub)
}

/** What the mod reads of Claude Code's list: each entry that has an id. Its numbers are kept only when the app reads
 * them, a time from 1970 to the year 2100 and a count from 0 to a thousand million, because the app refuses a row
 * for one it cannot. An entry with no start of its own started at `t`, when the list was read. */
export function listedOf(list: unknown, t: number): Listed[] {
  if (!Array.isArray(list)) return []
  return list.filter(a => typeof a?.id === 'string').map(a => ({
    id: a.id,
    kind: kindOf(a.teammateId, a.id),
    parent: typeof a.parentId === 'string' ? a.parentId : 'main',
    name: text(a.name),
    description: text(a.description),
    type: text(a.type),
    status: String(a.status ?? ''),
    model: text(a.lastRequest?.model) ?? text(a.model),
    effort: word(a.lastRequest?.effort) ?? word(a.effort),
    tokens: count(a.tokenCount) || null, // 0 until a request has come back: not measured yet
    window: count(a.contextWindowSize),
    startedAt: time(a.startTime) ?? t,
    lastAt: time(a.lastRequest?.at),
    ...cost(a.cost?.usd),
  }))
}

/** A teammate has an address in its team, and one in a pane of its own has it as its id. */
export const kindOf = (teammateId: unknown, id: string): Listed['kind'] => (!teammateId ? 'subagent' : teammateId === id ? 'pane' : 'teammate')
const cost = (v: unknown): { cost?: number } => {
  const usd = costOf(v)
  return usd === null ? {} : { cost: usd }
}
const text = (v: unknown): string | null => (typeof v === 'string' ? v : null)
export const word = (v: unknown): string | null => (typeof v === 'string' ? v : typeof v === 'number' ? String(v) : null)
const count = (v: unknown): number | null => (Number.isInteger(v) && (v as number) >= 0 && (v as number) <= 1_000_000_000 ? (v as number) : null)
const time = (v: unknown): number | null => (typeof v === 'number' && v >= 0 && v <= LATEST ? Math.floor(v) : null)

/** This session's way to the app: its Room, the socket's path as `qota socket` printed it or the sentence that says
 * why there is none, what the session says of itself, and the one post in flight. Claude Code's loader follows `$`
 * into plain functions only, so the hub is a record and these are functions. */
export type Hub = {
  readonly room: Room
  readonly session: Promise<Session>
  socket: Promise<Socket> // the last asking of `qota socket`; a path is kept, and a refusal is asked again
  askedAt: number // when `qota socket` was last asked, or the app last answered 410
  noSocket: boolean // the last asking was refused: a change posts nothing until ASK_AGAIN_MS have passed
  outdated: boolean // the app answered 410, as one that reads only protocol 1: the same wait
  flight: Promise<void> | null
  timer: { cancel(): void } | null // the gap's wait, or a failed post's
  tick: { cancel(): void } | null // the next post while an agent is at work
  earliest: number // the time the next post may start
  urgent: boolean // an end, or lines the app wants, waits: the next post goes at once
  changed: boolean // something happened since the last post was made
  want: ReadonlySet<string> // the agents whose lines the app's last answer asked for
  off: boolean // this hub posts no more: its session ended, a newer copy of the mod posts, or a post met a fault
  limits: Limit[] | null // the account's limits, once an answer carried them
  focus: Focus | null // the pane's focus, while Claude Code says it
}

export function hubOf($: any, room: Room, session: Promise<Session>): Hub {
  const hub: Hub = {
    room, session, socket: Promise.resolve({ refused: '' }), askedAt: 0, noSocket: false, outdated: false,
    flight: null, timer: null, tick: null, earliest: 0, urgent: false, changed: true, want: new Set(), off: false,
    limits: null, focus: null,
  }
  askSocket($, hub, ROOM) // the socket's first asking, at the session's start
  return hub
}

function askSocket($: any, hub: Hub, words: Words): Promise<Socket> {
  hub.askedAt = Date.now()
  hub.noSocket = false
  return (hub.socket = socketOf($, words).then(found => {
    hub.noSocket = 'refused' in found
    return found
  }))
}

/** The socket's path, or why there is none, in the words of the one who asks: a refusal older than `again` is asked again. */
async function reach($: any, hub: Hub, again: number, words: Words): Promise<Socket> {
  const found = await hub.socket
  return 'refused' in found && Date.now() - hub.askedAt >= again ? askSocket($, hub, words) : found
}

/** Posts the Room, now or as soon as the post in flight is answered and the gap has passed. An urgent change, such
 * as an agent's end, goes without the gap: a timer does not hold the session's exit, and a post in flight does. With
 * no socket, or an app older than this plugin, a change posts once ASK_AGAIN_MS have passed, and a question, `asked`,
 * posts at once. */
export function kick($: any, hub: Hub, urgent = false, asked = false): void {
  hub.urgent ||= urgent
  if (hub.off || hub.flight || !hub.changed || (hub.timer && !hub.urgent)) return
  if (!asked && (hub.noSocket || hub.outdated) && Date.now() - hub.askedAt < ASK_AGAIN_MS) return
  const wait = hub.urgent ? 0 : hub.earliest - Date.now()
  if (wait > 0) {
    hub.timer = $.clock.after(wait, () => {
      hub.timer = null
      kick($, hub)
    })
    return
  }
  for (const timer of [hub.timer, hub.tick]) timer?.cancel()
  hub.timer = hub.tick = null
  hub.urgent = false
  hub.flight = post($, hub).then(
    () => {
      hub.flight = null
      kick($, hub)
    },
    () => {
      // A fault post did not meet, such as a start whose `$` call rejected: posting again would meet it
      // again at once, so the Room posts no more in this session.
      hub.flight = null
      hub.off = true
    },
  )
}

/** Ends a hub's posting for good, its timers with it: its session has started again in this copy of the mod. A post
 * in flight is answered and posts nothing after it. */
export function retire(hub: Hub): void {
  hub.off = true
  for (const timer of [hub.timer, hub.tick]) timer?.cancel()
  hub.timer = hub.tick = null
}

/** The session's last post, at its end: the post in flight is answered, then one more goes at once, so the cost as it is
 * now reaches the app. It is the flight while it goes, so no other post overtakes it. Each post waits POST_MS at most,
 * inside the one bound Claude Code gives the end's hooks. */
export async function last($: any, hub: Hub): Promise<void> {
  while (hub.flight) await hub.flight
  if (hub.off) return
  for (const timer of [hub.timer, hub.tick]) timer?.cancel()
  hub.timer = hub.tick = null
  const flight = post($, hub)
  hub.flight = flight.then(
    () => {
      hub.flight = null
      kick($, hub)
    },
    () => {
      hub.flight = null
      hub.off = true // as kick's post: a fault the post did not meet would meet the next post too
    },
  )
  await flight
}

/** One post: Claude Code's list, then the whole Room, then the app's answer, which says the lines it lacks. An answered
 * post is told to the Room, which then lets go of an agent the list let go once a post has said its end. */
async function post($: any, hub: Hub): Promise<void> {
  const socket = await reach($, hub, ASK_AGAIN_MS, ROOM)
  if ('refused' in socket) return
  const session = await hub.session
  if (hub.off) return // retired while it waited
  const asked = Date.now() // an agent launched while the list is on its way is not in it
  // At a `-p` run's end Claude Code has no list to give, also to a post that a turn's end made just before: the post
  // says the agents of the list taken before, and the posts go on, so the session's end still makes its last.
  const list = await $.agent.list().catch(() => null)
  const { spent, rateLimits } = await spentOf($) // just after the list, so that the agents' costs and the total are of one moment
  if (hub.off) return
  // The week from the same read as the cost: a first turn's agents spend before its turn ends and says the limits, and
  // a post with a cost and no week would lose its dollars. This post carries them, so nothing more is posted for them.
  holdLimits(hub, rateLimits)
  const now = Date.now()
  hub.earliest = now + GAP_MS
  hub.changed = false
  if (list) hub.room.take({ t: asked, ev: 'roster', agents: listedOf(list, now) })
  const agents = hub.room.statements(hub.want)
  const said = { ...session, ...(hub.limits && { limits: hub.limits }), ...(hub.focus && { focus: hub.focus }), ...spent }
  let answer: { status: number; text: string }
  try {
    answer = await $.http.fetch('http://qotafolio/v2/session', {
      method: 'POST',
      socketPath: socket.path,
      headers: { 'content-type': 'application/json' },
      body: bodyOf({ session: said, agents }),
      timeoutMs: POST_MS,
    })
  } catch {
    // No app at the socket, or one that did not answer in time: the Room is posted again a second later.
    hub.changed = true
    hub.want = new Set()
    hub.earliest = Date.now() + AFTER_FAILURE_MS
    return
  }
  hub.want = new Set()
  if (answer.status === 410) {
    // An app that reads only protocol 1, as before its update: it is asked again later, and a question's answer says why.
    hub.outdated = true
    hub.askedAt = Date.now()
    hub.changed = true
    return
  }
  hub.outdated = false
  const read = answerOf(answer)
  if (read.older) {
    hub.off = true // a newer copy of the mod posts this session now
    return
  }
  // The agents whose end this post said: one the list let go after the post was made is still to be said.
  if (answer.status === 200) hub.room.take({ t: Date.now(), ev: 'answered', agents: agents.filter(a => a.endedAt !== null).map(a => a.id) })
  if (read.want.length > 0) {
    hub.want = new Set(read.want)
    hub.changed = hub.urgent = true
  }
  if (hub.room.atWork) {
    hub.tick = $.clock.after(TICK_MS, () => {
      hub.tick = null
      hub.changed = true
      kick($, hub)
    })
  }
}

/** What the app's answer to a post says: the agents whose lines it lacks, and whether a newer copy of the mod has the
 * seat. An answer that is not 200, or does not read, says neither. */
function answerOf(answer: { status: number; text: string }): { want: string[]; older: boolean } {
  if (answer.status !== 200) return { want: [], older: false }
  try {
    const said = JSON.parse(answer.text) as { want?: unknown; older?: unknown }
    const want = Array.isArray(said?.want) ? said.want.filter((id): id is string => typeof id === 'string') : []
    return { want, older: said?.older === true }
  } catch {
    return { want: [], older: false }
  }
}

/** The post's body, the one place it is made. Every string in it is made well formed first, each half of a pair of
 * units becoming U+FFFD, because the app's decoder refuses a row for one half emoji, and the text can come from Claude
 * Code already broken. Claude Code 2.1.332 and 2.1.334 both have toWellFormed. */
function bodyOf(post: { session: Session & { limits?: Limit[]; focus?: Focus; cost?: number; conversation?: string }; agents: Statement[] }): string {
  return JSON.stringify(post, (_, value) => (typeof value === 'string' ? value.toWellFormed() : value))
}

/** The socket's path, from the app's own `qota socket`. */
async function socketOf($: any, words: Words): Promise<Socket> {
  const said = await runQota($, 'socket', words)
  if ('refused' in said) return said
  const path = said.out.trim()
  return path ? { path } : { refused: `${words.failed}: qota socket printed nothing.` }
}

/** The room tool's answer: the Room's text, for the whole room or one agent. */
export function ask($: any, hub: Hub | undefined, agent: string | undefined): Promise<string> {
  return question($, hub, ROOM, 'GET', agent ? `room?agent=${encodeURIComponent(agent)}` : 'room')
}

/** What a person typed after `/deck`, `said`, to the app, and the sentence he reads. The app owns whether a session's
 * Deck may show and what each word means, so the word goes as it was typed, trimmed and in lower case. */
export async function press($: any, hub: Hub | undefined, said: string): Promise<string> {
  const word = said.trim().toLowerCase()
  return (await question($, hub, DECK, 'POST', word ? `deck?say=${encodeURIComponent(word)}` : 'deck')).trim()
}

/** What `work` gives, or undefined once ASK_MS have passed. A question keeps its own time, because Claude Code 2.1.332
 * ignores a request's timeout and waits 30 seconds, and skips the hook of a command after 10. */
function inTime<T>($: any, work: Promise<T>): Promise<T | undefined> {
  return new Promise((resolve, reject) => {
    const timer = $.clock.after(ASK_MS, () => resolve(undefined))
    work.then(resolve, reject).finally(() => timer.cancel())
  })
}

/** The app's text for one question, or the one sentence that says why there is none. The session posts its Room first,
 * so that the hub answers with it as it is now, and knows whose room this process sits in. An app that answers
 * late may still take what it was asked: the hub's queue takes a press while the app's main thread is busy. So the late
 * sentence of `/deck` says to look at the Deck first. */
async function question($: any, hub: Hub | undefined, words: Asking, method: 'GET' | 'POST', target: string): Promise<string> {
  if (!hub) return notInstalled(words)
  const found = await reach($, hub, 0, words)
  if ('refused' in found) return found.refused
  hub.changed = true
  kick($, hub, true, true)
  const posted = async () => {
    // The post in flight may be one that began before this question: the next one carries the Room as it is now.
    for (let i = 0; i < 3 && hub.flight; i++) await hub.flight
    return true
  }
  if (!(await inTime($, posted()))) return words.late
  if (hub.outdated) return words.outdated
  let answer: { status: number; text: string } | undefined
  try {
    answer = await inTime($, $.http.fetch(`http://qotafolio/v1/${target}`, { method, socketPath: found.path, timeoutMs: ASK_MS }))
  } catch (err: any) {
    // Claude Code 2.1.334 says, after "$.http.fetch(...) over <path>": "failed: ENOENT: ..." for a missing
    // socket, "failed: ECONNREFUSED: ..." for one nobody listens at, and "aborted: no complete answer
    // within 3000ms" for an app that does not answer.
    const message = String(err?.message ?? err)
    if (/failed: (ENOENT|ECONNREFUSED)\b/.test(message)) return `QotaFolio is not running, so ${words.cannot}. Open QotaFolio, then ${words.again}.`
    if (/aborted: no complete answer within/.test(message)) return words.late
    return `${words.failed}: ${message.split(/ (?:failed|aborted): /).pop()!.split('\n')[0]}`
  }
  if (!answer) return words.late
  if (answer.status === 200) return answer.text
  if (answer.status === 404) return words.outdated // a question the app does not know
  return `${words.failed}: ${answer.text.split('\n')[0]!.trim() || `the app answered ${answer.status}.`}`
}
