// The app's hub, over its Unix socket: the posts that tell it what each agent of this session is doing,
// and the question the `room` tool asks. Every call is spelled `$.noun.call(...)`, as Claude Code's loader
// requires, and every request carries a timeout, so a paused app never holds a turn or the session's exit.

import { runQota, type Words } from './qota.ts'
import type { Room } from './room.ts'
import type { Statement } from './statement.ts'

export const POST_MS = 300 // a post's wait: a paused app holds every exit for its timeout
export const ASK_MS = 3000 // the room question's wait
const GAP_MS = 100 // posts at most ten times a second; what changes meanwhile goes in the next
const AFTER_FAILURE_MS = 1000 // a post that failed is tried again a second later, at the earliest
// With no socket's path, as in a session that began before QotaFolio was first opened, a change asks
// `qota socket` again once this long has passed since it last asked. The room tool asks at each call.
const ASK_AGAIN_MS = 30_000

export const NOT_RUNNING = 'QotaFolio is not running, so the room cannot be read. Open QotaFolio, then ask again.'
export const ASK_TOO_SLOW = `QotaFolio did not answer within ${ASK_MS / 1000} seconds.`
const WORDS: Words = { what: 'the room', failed: 'QotaFolio could not read the room' }

/** What a session says of itself in each post. */
export type Session = {
  id: string
  name: string | null
  cwd: string
  claudeCode: string
  plugin: string
  lead: string | null
  member: string | null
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
  return ms >= 0 && ms <= 4_102_444_800_000
}

/** Holds the session's limits and posts them when they change. An answer that carries none, such as an
 * error's, keeps the last ones. */
export function noteLimits($: any, hub: Hub, rateLimits: unknown): void {
  const limits = limitsOf(rateLimits)
  if (limits.length === 0 || JSON.stringify(limits) === JSON.stringify(hub.limits)) return
  hub.limits = limits
  hub.saidNew = true
  kick($, hub)
}

/** Whether the session's terminal pane has the focus, as Claude Code says it: the engine's state `focus`. */
export type Focus = 'focused' | 'blurred'

/** Holds the pane's focus and posts it when it changes. `unknown`, and a build that says nothing, leave it out of
 * the posts, and the app reads the session's focus as unknown. */
export function noteFocus($: any, hub: Hub, said: unknown): void {
  const focus = said === 'focused' || said === 'blurred' ? said : null
  if (focus === hub.focus) return
  hub.focus = focus
  hub.saidNew = true
  kick($, hub)
}

/** This session's way to the app: its Room, the socket's path as `qota socket` printed it or the sentence
 * that says why there is none, what the session says of itself, and the one post in flight. Claude Code's
 * loader follows `$` into plain functions only, so the hub is a record and these are functions. */
export type Hub = {
  readonly room: Room
  readonly session: Promise<Session>
  socket: Promise<Socket> // the last asking of `qota socket`; a path is kept, and a refusal is asked again
  askedAt: number
  noSocket: boolean // the last asking was refused: a change posts nothing until ASK_AGAIN_MS have passed
  flight: Promise<void> | null
  timer: { cancel(): void } | null
  earliest: number // the time the next post may start
  urgent: boolean // an end waits: the next post goes at once, so that the session's exit does not lose it
  off: boolean // no app this plugin can post to
  limits: Limit[] | null // the account's limits, once an answer carried them
  focus: Focus | null // the pane's focus, while Claude Code says it
  saidNew: boolean // the limits or the focus changed since the last post the app answered
}

export function hubOf($: any, room: Room, session: Promise<Session>): Hub {
  const hub: Hub = {
    room, session, socket: Promise.resolve({ refused: '' }), askedAt: 0, noSocket: false,
    flight: null, timer: null, earliest: 0, urgent: false, off: false, limits: null, focus: null, saidNew: false,
  }
  askSocket($, hub) // the socket's first asking, at the session's start
  return hub
}

function askSocket($: any, hub: Hub): Promise<Socket> {
  hub.askedAt = Date.now()
  hub.noSocket = false
  return (hub.socket = socketOf($).then(found => {
    hub.noSocket = 'refused' in found
    return found
  }))
}

/** The socket's path, or why there is none: a refusal older than `again` is asked again. */
async function reach($: any, hub: Hub, again: number): Promise<Socket> {
  const found = await hub.socket
  return 'refused' in found && Date.now() - hub.askedAt >= again ? askSocket($, hub) : found
}

/** Posts what changed, now or as soon as the post in flight is answered and the gap has passed. An urgent
 * change, an agent's end, goes without the gap: a timer does not hold the session's exit, and a post in
 * flight does. */
export function kick($: any, hub: Hub, urgent = false): void {
  hub.urgent ||= urgent
  if (hub.off || hub.flight || !(hub.room.changed || hub.saidNew) || (hub.timer && !hub.urgent)) return
  if (hub.noSocket && Date.now() - hub.askedAt < ASK_AGAIN_MS) return
  const wait = hub.urgent ? 0 : hub.earliest - Date.now()
  if (wait > 0) {
    hub.timer = $.clock.after(wait, () => {
      hub.timer = null
      kick($, hub)
    })
    return
  }
  hub.timer?.cancel()
  hub.timer = null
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

/** Ends a hub's posting for good, its timer with it: its session has ended, as at `/clear`. A post in
 * flight is answered and posts nothing after it. */
export function retire(hub: Hub): void {
  hub.off = true
  hub.timer?.cancel()
  hub.timer = null
}

async function post($: any, hub: Hub): Promise<void> {
  const socket = await reach($, hub, ASK_AGAIN_MS)
  if ('refused' in socket) return
  const session = await hub.session
  if (hub.off) return // retired while it waited
  const now = Date.now()
  hub.earliest = now + GAP_MS
  const { statements, failed } = hub.room.statements(now)
  if (statements.length === 0 && !hub.saidNew) return
  const saidNew = hub.saidNew
  hub.saidNew = false
  const said = { ...session, ...(hub.limits && { limits: hub.limits }), ...(hub.focus && { focus: hub.focus }) }
  let answer: { status: number; text: string }
  try {
    answer = await $.http.fetch('http://qotafolio/v1/session', {
      method: 'POST',
      socketPath: socket.path,
      headers: { 'content-type': 'application/json' },
      body: bodyOf({ session: said, agents: statements }),
      timeoutMs: POST_MS,
    })
  } catch {
    // No app at the socket, or one that did not answer in time: the agents stay changed.
    failed()
    hub.saidNew ||= saidNew
    hub.earliest = Date.now() + AFTER_FAILURE_MS
    return
  }
  if (answer.status === 410) {
    // An app that speaks another version of the hub: nothing this plugin posts can reach it.
    hub.off = true
    return
  }
  if (answer.status === 400) {
    // The app read the post and will not take it, so the same bytes would be refused again: the agents are
    // not marked changed by it, and each goes out at its own next change.
    return
  }
  if (answer.status !== 200) {
    failed()
    hub.saidNew ||= saidNew
    hub.earliest = Date.now() + AFTER_FAILURE_MS
    return
  }
  // The app held no seat for this session, as after its own restart: it is told everything again.
  if (seatIsNew(answer.text)) hub.room.all()
}

/** The post's body, the one place it is made. Every string in it is made well formed first, each half of a
 * pair of units becoming U+FFFD, because the app's decoder refuses a whole post for one half emoji, and the
 * text can come from Claude Code already broken. Claude Code 2.1.332 and 2.1.334 both have toWellFormed. */
function bodyOf(post: { session: Session & { limits?: Limit[]; focus?: Focus }; agents: Statement[] }): string {
  return JSON.stringify(post, (_, value) => (typeof value === 'string' ? value.toWellFormed() : value))
}

function seatIsNew(text: string): boolean {
  try {
    return (JSON.parse(text) as { seat?: unknown })?.seat === 'new'
  } catch {
    return false
  }
}

/** The socket's path, from the app's own `qota socket`. */
async function socketOf($: any): Promise<Socket> {
  const said = await runQota($, 'socket', WORDS)
  if ('refused' in said) return said
  const path = said.out.trim()
  return path ? { path } : { refused: `${WORDS.failed}: qota socket printed nothing.` }
}

/** The room tool's answer: the app's text, or the one sentence that says why there is none. A session that
 * finds the socket only now posts itself first, so that the hub answers with its room. */
export async function ask($: any, hub: Hub, agent: string | undefined): Promise<string> {
  const before = hub.noSocket
  const found = await reach($, hub, 0)
  if ('refused' in found) return found.refused
  if (before) {
    kick($, hub, true)
    await hub.flight
  }
  const query = agent ? `?agent=${encodeURIComponent(agent)}` : ''
  let answer: { status: number; text: string }
  try {
    answer = await $.http.fetch(`http://qotafolio/v1/room${query}`, { socketPath: found.path, timeoutMs: ASK_MS })
  } catch (err: any) {
    // Claude Code 2.1.334 says, after "$.http.fetch(...) over <path>": "failed: ENOENT: ..." for a missing
    // socket, "failed: ECONNREFUSED: ..." for one nobody listens at, and "aborted: no complete answer
    // within 3000ms" for an app that does not answer.
    const message = String(err?.message ?? err)
    if (/failed: (ENOENT|ECONNREFUSED)\b/.test(message)) return NOT_RUNNING
    // Claude Code 2.1.332 ignores the timeout and waits its own 30 seconds: say the wait it really took.
    const waited = /aborted: no complete answer within (\d+)ms/.exec(message)
    if (waited) return Number(waited[1]) === ASK_MS ? ASK_TOO_SLOW : `QotaFolio did not answer within ${Math.round(Number(waited[1]) / 1000)} seconds.`
    return `${WORDS.failed}: ${message.split(/ (?:failed|aborted): /).pop()!.split('\n')[0]}`
  }
  if (answer.status === 200) return answer.text
  return `${WORDS.failed}: ${answer.text.split('\n')[0]!.trim() || `the app answered ${answer.status}.`}`
}
