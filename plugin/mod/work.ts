// What each turn of this process's loops took, pure, as post says it in `work`: the contract is the head of
// kit/room/Said.swift, and kit/engine/estimates/Run.swift says what each field means.
//
// A loop is the main loop or an agent. A turn is one run of a loop, from what woke it until it stops, and Claude Code gives
// it an id that its start, each of its requests and its end carry. register.ts hands the record what the hooks hear, and
// hub.ts hands it Claude Code's list of agents before each post, asks it what to say, and tells it what the app took. So it
// reads no clock and calls nothing: an event carries its time.
//
// - An entry is the turn's totals so far, never a difference, and it is said again until the app has taken its last change.
//   A turn that has ended and whose last change was taken is forgotten.
// - A turn is said once a request of it was answered, its conversation is known, and so is its loop's kind.
// - What nobody told this copy of the mod is left out. The app fills it from what another copy said, and a word that is
//   missing costs little where a wrong one is believed. A copy that Claude Code loaded in the middle has heard no launch,
//   and Claude Code's list gives it each agent's kind, type and parent. That list holds every agent but a workflow's.
// - A brief, a message and an answer are read for their length or their first words as they pass, and no text is kept.
//
// One record serves the process. It outlives a session that starts again, because each turn says its own conversation.

import { count } from './list.ts'
import type { Kind, Listed, TurnSaid, Usage } from './statement.ts'

export const KEPT = 1_000 // the loops, and the turns, that the record holds at most, as when no app takes them
export const SAID = 50 // the turns one post says at most: about 25 KB

/** One thing that the record hears. `agent` is Claude Code's agent id, `main` for the main loop. */
export type Heard =
  /** Claude Code is about to resume the agent: for a message, and for a notice too. */
  | { ev: 'resume'; agent: string }
  /** A launch came back with its agent. `begun` is how many requests the parent had begun when the launch was raised. */
  | { ev: 'launch'; agent: string; kind: LoopKind; parent: string; type: string | null; workflow: string | null; background: boolean | null; briefChars: number | null; begun: number | null }
  | { ev: 'start'; t: number; turn: string; agent: string; text: string }
  /** The conversation that the turn runs in, which is asked for when the turn's record begins. */
  | { ev: 'conversation'; turn: string; id: string }
  /** What the session had cost when it started, or when this copy of the mod was loaded into it. Null when it does not say. */
  | { ev: 'cost'; dollars: number | null }
  /** A request is about to go: the one at `index` in its turn, from 0. */
  | { ev: 'step'; t: number; turn: string; agent: string; index: number }
  /** A request was answered, on the model and the effort that it was sent with. */
  | { ev: 'answer'; t: number; turn: string; model: string; effort: string | null; usage: Usage }
  /** A request's answer is whole, and asked for so many tool calls. It comes after `answer`. */
  | { ev: 'calls'; turn: string; calls: number }
  | { ev: 'end'; t: number; turn: string; reason: string | null; answerChars: number }
  /** Claude Code's list, asked for at `t`. */
  | { ev: 'list'; t: number; agents: Listed[] }

type LoopKind = Kind | 'workflow'

type Loop = {
  readonly id: string
  kind: LoopKind | null // as its launch or the list gave it, and then for good
  unlisted: boolean // a list asked for after its first request does not name it: it is a workflow's agent
  type: string | null
  parent: string | null
  workflow: string | null
  background: boolean | null
  begun: number // the requests this copy heard begin
  askedAt: number | null // when the first of them began
  first: string | null // the first turn this copy heard of
  launch: { briefChars: number | null; begun: number | null } | null // its launch, when this copy heard it
  resumed: boolean
}

type Turn = {
  readonly id: string
  readonly loop: Loop
  /** The entry as it will be said, but for what its loop says. `whole` is not known until its first request. */
  readonly entry: Omit<TurnSaid, 'whole' | 'agent' | 'kind' | 'conversation'> & { whole?: boolean; conversation?: string }
  leadChars: number | null // the length of its lead's message, for a pane's first turn until the session's cost is read
  ended: boolean
  changes: number
  taken: number // the changes that the app has taken
}

/** What one post says: the turns, each at a change of it, and whether more of them wait. */
export type Owed = { turns: { turn: Turn; change: number; said: TurnSaid }[]; more: boolean }
export const NOTHING: Owed = { turns: [], more: false }

/** Does a part of the record's work, and drops a fault in it: the record never costs the session or the Room anything. */
export function quietly<T>(work: () => T, otherwise: T): T {
  try {
    return work()
  } catch {
    return otherwise
  }
}

export class Work {
  private readonly loops = new Map<string, Loop>() // the one heard of longest ago first
  private readonly turns = new Map<string, Turn>() // the one that began first is first
  private cost: number | null | undefined // undefined until it is read

  /** Takes one event. True when a turn's record began with it, and wants its conversation. */
  take(e: Heard): boolean {
    switch (e.ev) {
      case 'resume':
        this.loopOf(e.agent).resumed = true
        return false
      case 'launch':
        this.launch(e)
        return false
      case 'start': {
        const known = this.turns.get(e.turn)
        const turn = known ?? this.begin(e.turn, e.agent, e.t, true)
        this.opens(turn, e.text)
        turn.changes++
        return !known
      }
      case 'step': {
        const loop = this.loopOf(e.agent)
        loop.begun++
        loop.askedAt ??= e.t
        const known = this.turns.get(e.turn)
        const turn = known ?? this.begin(e.turn, e.agent, e.t, e.index === 0)
        turn.entry.whole ??= e.index === 0
        return !known
      }
      case 'conversation':
        return this.change(e.turn, turn => (turn.entry.conversation = e.id))
      case 'cost':
        this.cost = e.dollars
        for (const turn of this.turns.values()) if (turn.leadChars !== null) this.opensPane(turn)
        return false
      case 'answer':
        return this.change(e.turn, turn => answered(turn.entry, e))
      case 'calls':
        return this.change(e.turn, ({ entry }) => (entry.steps = (entry.steps ?? 0) + e.calls))
      case 'end':
        return this.change(e.turn, turn => this.end(turn, e))
      case 'list':
        this.list(e.t, new Map(e.agents.map(l => [l.id, l])))
        return false
    }
  }

  /** How many requests a loop has begun, as this copy counts them, or null for one it has not heard of. */
  begun(agent: string): number | null {
    return this.loops.get(agent)?.begun ?? (agent === 'main' ? 0 : null)
  }

  /** Whether this copy heard Claude Code resume the agent. */
  resumed(agent: string): boolean {
    return this.loops.get(agent)?.resumed === true
  }

  /** The turns that changed since the app took them, oldest first, as many as one post says. */
  owed(): Owed {
    const turns: Owed['turns'] = []
    for (const turn of this.turns.values()) {
      const kind = turn.loop.kind ?? (turn.loop.unlisted ? 'workflow' : null)
      const { conversation } = turn.entry
      if (turn.changes === turn.taken || turn.entry.requests === 0 || !conversation || !kind) continue
      if (turns.length === SAID) return { turns, more: true }
      const { id: agent, type, parent, workflow, background } = turn.loop
      const said: TurnSaid = {
        ...turn.entry, conversation, whole: turn.entry.whole === true, agent, kind, ...(type && { type }), ...(parent && { parent }),
        ...(workflow && { workflow }), ...(background !== null && { background }),
      }
      turns.push({ turn, change: turn.changes, said })
    }
    return { turns, more: false }
  }

  /** The app took these. A turn that changed since is said again. */
  took(turns: Owed['turns']): void {
    for (const { turn, change } of turns) {
      turn.taken = Math.max(turn.taken, change)
      if (turn.ended && turn.taken === turn.changes && this.turns.get(turn.id) === turn) this.turns.delete(turn.id)
    }
  }

  private change(id: string, by: (turn: Turn) => void): false {
    const turn = this.turns.get(id)
    if (turn) {
      turn.changes++
      by(turn)
    }
    return false
  }

  /** A loop, heard of now. */
  private loopOf(id: string): Loop {
    let loop = this.loops.get(id)
    if (loop) this.loops.delete(id)
    else {
      if (this.loops.size >= KEPT) for (const old of this.loops.keys()) if (old !== 'main') { this.loops.delete(old); break }
      loop = {
        id, kind: id === 'main' ? 'main' : null, unlisted: false, type: null, parent: null, workflow: null, background: null,
        begun: 0, askedAt: null, first: null, launch: null, resumed: false,
      }
    }
    this.loops.set(id, loop)
    return loop
  }

  /** A turn's record, from its start or, when nobody heard that, from its first request heard. `fromStart` when no request
   * of it came before. */
  private begin(id: string, agent: string, t: number, fromStart: boolean): Turn {
    if (this.turns.size >= KEPT) this.forgetOne()
    const loop = this.loopOf(agent)
    const turn: Turn = {
      id, loop, leadChars: null, ended: false, changes: 0, taken: 0,
      entry: { turn: id, model: '', startedAt: t, endedAt: t, requests: 0, first: 0, last: 0, input: 0, written5m: 0, written1h: 0, read: 0, output: 0, firstRead: 0, lastOutput: 0 },
    }
    const begun = fromStart && loop.parent ? this.begun(loop.parent) : null
    if (begun !== null) turn.entry.parentAtStart = begun
    loop.first ??= id
    if (loop.first === id && loop.launch) launched(turn, loop.launch)
    this.turns.set(id, turn)
    return turn
  }

  /** The oldest turn that has ended goes, and when none has, the oldest. */
  private forgetOne(): void {
    let oldest: string | undefined
    for (const turn of this.turns.values()) {
      oldest ??= turn.id
      if (turn.ended) {
        oldest = turn.id
        break
      }
    }
    if (oldest !== undefined) this.turns.delete(oldest)
  }

  /** An agent's first turn begins before its launch comes back, so the launch finds the turn, or waits for it. */
  private launch(e: Extract<Heard, { ev: 'launch' }>): void {
    const loop = this.loopOf(e.agent)
    loop.kind ??= e.kind
    loop.parent ??= e.parent
    loop.type ??= e.type
    loop.workflow = e.workflow
    loop.background = e.background
    loop.launch = { briefChars: e.briefChars, begun: e.begun }
    const first = loop.first === null ? undefined : this.turns.get(loop.first)
    if (first) launched(first, loop.launch)
    this.changed(loop)
  }

  private changed(loop: Loop): void {
    for (const turn of this.turns.values()) if (turn.loop === loop) turn.changes++
  }

  /** What woke a turn, from the text it began with. A word that is known stands. */
  private opens(turn: Turn, text: string): void {
    const { loop, entry } = turn
    if (entry.opened) return
    const main = loop.id === 'main', first = loop.first === turn.id
    const message = MESSAGE.exec(text)
    if (NOTICE.test(text)) entry.opened = 'report'
    else if (text === '' || FRAMED.test(text)) return
    else if (!main) {
      // An agent whose first turn heard is no launch is older than this copy, or a command that runs as a fork.
      if (!first || loop.resumed) entry.opened = 'message'
    } else if (!message) entry.opened = 'person'
    else if (first && message[1]) {
      // In a teammate's own process the first turn is its launch: its lead's message, in a session that has cost nothing.
      const inside = text.slice(message[0].length), end = inside.indexOf('</teammate-message>')
      turn.leadChars = (end < 0 ? inside : inside.slice(0, end)).trim().length
      this.opensPane(turn)
    } else entry.opened = 'message'
  }

  private opensPane(turn: Turn): void {
    if (typeof this.cost !== 'number' || turn.leadChars === null) return
    turn.entry.opened = this.cost === 0 ? 'launch' : 'message'
    if (this.cost === 0) turn.entry.briefChars = turn.leadChars
    turn.leadChars = null
    turn.changes++
  }

  private end(turn: Turn, e: Extract<Heard, { ev: 'end' }>): void {
    const { loop, entry } = turn
    turn.ended = true
    entry.endedAt = e.t
    if (e.reason) entry.outcome = e.reason
    if (loop.id !== 'main') entry.answerChars = e.answerChars
    const begun = entry.whole && loop.parent ? this.begun(loop.parent) : null
    // Below the start's, the parent was forgotten between, and counted from 0 again.
    if (begun !== null && begun >= (entry.parentAtStart ?? 0)) entry.parentAtEnd = begun
    if (entry.requests === 0) this.turns.delete(turn.id)
  }

  private list(t: number, listed: ReadonlyMap<string, Listed>): void {
    for (const loop of this.loops.values()) {
      if (loop.id === 'main' || (loop.kind && loop.type && loop.parent)) continue
      const l = listed.get(loop.id)
      if (!l) {
        loop.unlisted ||= loop.askedAt !== null && loop.askedAt < t
        continue
      }
      const { kind, type, parent } = loop
      loop.kind ??= l.kind
      loop.type ??= l.type
      loop.parent ??= l.parent
      if (loop.kind !== kind || loop.type !== type || loop.parent !== parent) this.changed(loop)
    }
  }
}

/** A task's notice, which Claude Code writes as a turn's text: to the main loop as it is, and to an agent under a frame of a
 * few sentences, which it can write over other things that no person and no agent wrote. */
const NOTICE = /^\s*(?:\[SYSTEM NOTIFICATION\b[\s\S]*?)?<task-notification\b/
const FRAMED = /^\s*\[SYSTEM NOTIFICATION\b/
/** The envelope of a message from a teammate or from another session, with the line that Claude Code can write over it. The
 * group is there for a message of a team's lead, whose name in its envelope is always `team-lead`. */
const MESSAGE = /^\s*(?:(?:Another Claude|A peer) session sent a message[^\n]*\n)?<(?:teammate-message\b(\s+teammate_id="team-lead")?|cross-session-message\b)[^>]*>/

/** The turn that a launch started. */
function launched(turn: Turn, { briefChars, begun }: NonNullable<Loop['launch']>): void {
  turn.entry.opened = 'launch'
  if (briefChars !== null) turn.entry.briefChars = briefChars
  if (begun !== null) turn.entry.parentAtStart = begun
}

/** Adds one answered request to its turn. Cache writes whose length of life Claude Code does not name are of five minutes,
 * as it prices them. */
function answered(entry: Turn['entry'], { t, model, effort, usage }: Extract<Heard, { ev: 'answer' }>): void {
  const of = (v: unknown): number => count(v) ?? 0
  const input = of(usage.input_tokens), read = of(usage.cache_read_input_tokens), written = of(usage.cache_creation_input_tokens)
  const named = count(usage.ephemeral_5m_input_tokens) !== null && count(usage.ephemeral_1h_input_tokens) !== null
  const hour = named ? Math.min(written, of(usage.ephemeral_1h_input_tokens)) : 0
  entry.requests++
  entry.last = input + read + written
  if (entry.requests === 1) [entry.first, entry.firstRead] = [entry.last, read]
  entry.input += input
  entry.read += read
  entry.written1h += hour
  entry.written5m += written - hour
  entry.lastOutput = of(usage.output_tokens)
  entry.output += entry.lastOutput
  entry.model = usage.model || model
  if (effort) entry.effort = effort
  else delete entry.effort
  entry.endedAt = t
}
