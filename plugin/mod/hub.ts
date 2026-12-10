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

/** This session's way to the app: its Room, the socket's path as `qota socket` printed it or the sentence
 * that says why there is none, what the session says of itself, and the one post in flight. Claude Code's
 * loader follows `$` into plain functions only, so the hub is a record and these are functions. */
export type Hub = {
  readonly room: Room
  readonly socket: Promise<Socket>
  readonly session: Promise<Session>
  flying: boolean
  timer: { cancel(): void } | null
  earliest: number // the time the next post may start
  urgent: boolean // an end waits: the next post goes at once, so that the session's exit does not lose it
  off: boolean // no app this plugin can post to
}

export const hubOf = (room: Room, socket: Promise<Socket>, session: Promise<Session>): Hub =>
  ({ room, socket, session, flying: false, timer: null, earliest: 0, urgent: false, off: false })

/** Posts what changed, now or as soon as the post in flight is answered and the gap has passed. An urgent
 * change, an agent's end, goes without the gap: a timer does not hold the session's exit, and a post in
 * flight does. */
export function kick($: any, hub: Hub, urgent = false): void {
  hub.urgent ||= urgent
  if (hub.off || hub.flying || !hub.room.changed || (hub.timer && !hub.urgent)) return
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
  hub.flying = true
  post($, hub).then(
    () => {
      hub.flying = false
      kick($, hub)
    },
    () => {
      // A fault post did not meet, such as a start whose `$` call rejected: posting again would meet it
      // again at once, so the Room posts no more in this session.
      hub.flying = false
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
  const socket = await hub.socket
  if ('refused' in socket) {
    hub.off = true
    return
  }
  const session = await hub.session
  if (hub.off) return // retired while it waited
  const now = Date.now()
  hub.earliest = now + GAP_MS
  const { statements, failed } = hub.room.statements(now)
  if (statements.length === 0) return
  let answer: { status: number; text: string }
  try {
    answer = await $.http.fetch('http://qotafolio/v1/session', {
      method: 'POST',
      socketPath: socket.path,
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ session, agents: statements } satisfies { session: Session; agents: Statement[] }),
      timeoutMs: POST_MS,
    })
  } catch {
    // No app at the socket, or one that did not answer in time: the agents stay changed.
    failed()
    hub.earliest = Date.now() + AFTER_FAILURE_MS
    return
  }
  if (answer.status === 410) {
    // An app that speaks another version of the hub: nothing this plugin posts can reach it.
    hub.off = true
    return
  }
  if (answer.status !== 200) {
    failed()
    hub.earliest = Date.now() + AFTER_FAILURE_MS
    return
  }
  // The app held no seat for this session, as after its own restart: it is told everything again.
  if (seatIsNew(answer.text)) hub.room.all()
}

function seatIsNew(text: string): boolean {
  try {
    return (JSON.parse(text) as { seat?: unknown })?.seat === 'new'
  } catch {
    return false
  }
}

/** The socket's path, from the app's own `qota socket`. */
export async function socketOf($: any): Promise<Socket> {
  const said = await runQota($, 'socket', WORDS)
  if ('refused' in said) return said
  const path = said.out.trim()
  return path ? { path } : { refused: `${WORDS.failed}: qota socket printed nothing.` }
}

/** The room tool's answer: the app's text, or the one sentence that says why there is none. */
export async function ask($: any, socket: Promise<Socket>, agent: string | undefined): Promise<string> {
  const found = await socket
  if ('refused' in found) return found.refused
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
