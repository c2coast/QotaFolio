// The Room as one process of Claude Code sees it, pure: the main loop's row, and the row of each agent in Claude
// Code's own list of agents, from a stream of events.
//
// Claude Code's list is the only source of who exists and in what state. hub.ts reads it before each post and hands
// it to `take` as a `roster` event, so the Room reads no clock and calls nothing: every event carries its time. An
// agent's identity, parent, kind, status, model, effort, context and start come from the list taken last, but for an
// end the mod heard while the list still says the agent runs. The Room keeps notes, by agent id, of what only the
// stream says: each loop's phase, its tool's caption and its lines. An event for an agent it has no notes for starts
// them, and a list lets go of the notes of every agent that is neither the main loop nor in it, but for an agent whose
// end the mod heard, which the posts name until the app has answered one. The main loop is not in the list, so its own
// row comes from its notes. A row carries its lines in the post that first says a change of them, and again when the
// app's answer wants them. A tool's start is the end of its block in the stream, and its end is the agent's next step,
// because the mod hooks no tool of Claude Code's.

import { CaptionScanner, LINES, clean, clip, first, firstSentence, fold, gist, isAgentTool, last, said } from './lines.ts'

import type { Chunk, Doing, Event, Line, Listed, Phase, Statement, Status } from './statement.ts'

const HEAD = 160 // the block in progress: its first characters, which the text shows
const TAIL = 400 // and its last, which a card shows
const SAID_READ = 1_200 // a block's start, kept for its said line

/** Claude Code's word for an agent's state, as a row says it. A word that is not here is an agent at work. */
const STATUS: Readonly<Record<string, Status>> = {
  pending: 'running', running: 'running', waiting: 'waiting', idle: 'idle', completed: 'finished', failed: 'failed', killed: 'stopped',
}
const statusOf = (word: string): Status => STATUS[word] ?? 'running'
type Ended = 'finished' | 'failed' | 'stopped'
const ended = (status: Status): status is Ended => status === 'finished' || status === 'failed' || status === 'stopped'

type Call = { id: string; name: string; scan: CaptionScanner; startedAt: number | null }

/** What the stream says of one loop, which Claude Code's list does not keep. */
type Notes = {
  born: number // when its notes began: a list asked for before then cannot name it
  parent: string | null // as its launch said: the agent its end is told to, until a list says
  status: 'running' | 'waiting' | 'idle' // as the stream says it, which only the main loop's row shows
  doing: { phase: Phase; since: number }
  lines: Line[]
  text: number // how many times its lines have changed
  sent: number // that count when a post last carried its lines
  heard: { status: Ended; at: number } | null // its end, as the mod heard it, until it works again
  parting: Listed | null // its last entry, after the list let it go, until a post that names it is answered
  failure: string | null
  calls: Map<number, Call> // this step's calls by block index, as they are typed and run
  ran: Map<string, Extract<Line, { kind: 'ran' }>> // the ran lines that wait for their result, by call id
  block: number | null // the text block in progress
  head: string // the block's start, for its said line
  headAt: number
  shown: { head: string; tail: string } // the block in progress, as the writing phase shows it
}

/** What a row says of the main loop that the list says of an agent. */
type Own = { model: string | null; effort: string | null; tokens: number | null; window: number | null; startedAt: number }

export class Room {
  private readonly notes = new Map<string, Notes>()
  private listed = new Map<string, Listed>()
  private readonly own: Own
  cwd = ''
  home = ''

  constructor(t: number) {
    this.own = { model: null, effort: null, tokens: null, window: null, startedAt: t }
    this.notes.set('main', blank(null, t))
  }

  /** Takes one event. Returns the calls of the agent's last step that ended with it, whose results the agent's
   * transcript now holds. */
  take(e: Event): string[] {
    if (e.ev === 'roster') {
      const before = this.listed
      this.listed = new Map(e.agents.map(l => [l.id, l]))
      for (const [id, a] of this.notes) {
        if (id === 'main' || this.listed.has(id)) a.parting = null
        // A headless session's list lets an agent go just after its end, and may never say the end: an agent whose end
        // the mod heard is posted from its last entry until the app has answered a post that says it.
        else if (a.heard && (a.parting || before.has(id))) a.parting ??= before.get(id)!
        else if (a.born < e.t) this.notes.delete(id)
      }
      return []
    }
    if (e.ev === 'answered') {
      for (const id of e.agents) if (this.notes.get(id)?.parting) this.notes.delete(id)
      return []
    }
    const a = this.notesOf(e.agent, e.t)
    switch (e.ev) {
      case 'spawn':
        this.spawn(a, e)
        return []
      case 'resume':
        a.status = 'running'
        a.heard = null
        a.failure = null
        this.phase(a, 'calling', e.t)
        this.brief(a, e.agent, e.text, e.t)
        return []
      case 'turn':
        this.brief(a, e.agent, e.text, e.t)
        return []
      case 'step':
        if (e.agent === 'main') Object.assign(this.own, { model: e.model, effort: e.effort ?? this.own.effort })
        return this.step(a, e.t)
      case 'chunk':
        this.chunk(a, e.agent, e.chunk, e.t)
        return []
      case 'complete': {
        this.said(a)
        this.started(a, e.t)
        const done = this.toolsEnd(a, e.t)
        a.status = 'idle'
        this.phase(a, 'idle', e.t)
        return done
      }
      case 'report':
        this.report(a, e.agent, e.status, e.text, e.t)
        return []
      case 'results':
        for (const r of e.results) {
          const line = a.ran.get(r.id)
          if (!line) continue
          Object.assign(line, fold(line.tool, r.text, r.isError))
          a.ran.delete(r.id)
          a.text++
        }
        return []
      case 'failure':
        a.failure = clip(clean(e.text), 400)
        return []
      case 'window':
        this.own.window = e.window
        return []
      case 'compacting':
        this.phase(a, 'compacting', e.t)
        return []
      case 'compacted':
        if (!e.skipped) {
          if (e.after !== undefined && e.agent === 'main') this.own.tokens = e.after
          this.line(a, { t: e.t, kind: 'compacted', text: 'context compacted', ...(e.before !== undefined ? { before: e.before } : {}), ...(e.after !== undefined ? { after: e.after } : {}) })
        }
        this.phase(a, a.status === 'idle' ? 'idle' : 'calling', e.t)
        return []
      case 'receive':
        this.receive(a, e.from, e.text, e.t)
        return []
    }
  }

  private notesOf(id: string, t: number): Notes {
    let a = this.notes.get(id)
    if (!a) this.notes.set(id, (a = blank(null, t)))
    return a
  }

  /** The agent an agent's end is told to: its parent as its launch said, else as the list says, else the main loop. */
  private parentOf(id: string): string {
    return this.notes.get(id)?.parent ?? this.listed.get(id)?.parent ?? 'main'
  }

  private spawn(a: Notes, e: Extract<Event, { ev: 'spawn' }>): void {
    a.parent = e.parent
    a.status = 'running'
    // A pane runs in a process of its own and streams nothing here: its own process posts it.
    this.phase(a, e.kind === 'pane' ? 'idle' : 'calling', e.t)
    this.brief(a, e.agent, e.brief, e.t)
    this.line(this.notesOf(e.parent, e.t), { t: e.t, kind: 'launched', agent: e.agent, text: clip(clean(e.description || e.name || e.type || e.agent), 160) })
  }

  private step(a: Notes, t: number): string[] {
    this.said(a)
    this.started(a, t)
    const done = this.toolsEnd(a, t)
    a.status = 'running'
    a.heard = null
    this.phase(a, 'calling', t)
    return done
  }

  private chunk(a: Notes, agent: string, c: Chunk, t: number): void {
    // A block's end is the next block's start: a call whose block ended starts to run.
    if (c.kind !== 'input' && 'index' in c) this.started(a, t, c.index)
    switch (c.kind) {
      case 'text': {
        if (a.block !== c.index) {
          this.said(a)
          a.block = c.index
          a.headAt = t
          a.shown = { head: '', tail: '' }
        }
        if (a.head.length < SAID_READ) a.head = first(a.head + c.text, SAID_READ)
        if (a.shown.head.length < HEAD * 2) a.shown.head = first(a.shown.head + c.text, HEAD * 2)
        a.shown.tail = last(a.shown.tail + c.text, TAIL)
        this.phase(a, 'writing', t)
        return
      }
      case 'thinking':
        this.said(a)
        this.phase(a, 'thinking', t)
        return
      case 'tool':
        this.said(a)
        a.calls.set(c.index, { id: c.id, name: c.name, scan: new CaptionScanner(c.name), startedAt: null })
        this.place(a, t)
        return
      case 'input': {
        const call = a.calls.get(c.index)
        if (call) call.scan.feed(c.json)
        return
      }
      case 'stop': {
        this.said(a)
        this.started(a, t)
        const u = c.usage
        if (agent !== 'main') return
        // The context the next request carries: this request's whole input and its output, which is what Claude
        // Code's own tokenCount counts for an agent.
        if (u) this.own.tokens = (u.input_tokens ?? 0) + (u.cache_read_input_tokens ?? 0) + (u.cache_creation_input_tokens ?? 0) + (u.output_tokens ?? 0)
        if (u?.model) this.own.model = u.model
        return
      }
    }
  }

  /** The calls whose block has ended start to run: every one before `index`, or all of them. */
  private started(a: Notes, t: number, index = Infinity): void {
    let moved = false
    for (const [i, call] of a.calls) {
      if (i < index && call.startedAt === null) {
        call.startedAt = t
        moved = true
      }
    }
    if (moved) this.place(a, t)
  }

  /** The step's calls have ended: each becomes a ran line, whose result comes when the transcript is read.
   * An Agent call has its launched line already. */
  private toolsEnd(a: Notes, t: number): string[] {
    const done: string[] = []
    for (const call of a.calls.values()) {
      if (call.startedAt === null || isAgentTool(call.name)) continue
      const line: Extract<Line, { kind: 'ran' }> = { t: call.startedAt, kind: 'ran', tool: call.name, text: call.scan.caption(this.cwd, this.home), ms: t - call.startedAt }
      this.line(a, line)
      a.ran.set(call.id, line)
      done.push(call.id)
    }
    a.calls.clear()
    return done
  }

  /** The phase that the calls of this step make: one composing, else one running, else its own agents. */
  private place(a: Notes, t: number): void {
    const calls = [...a.calls.values()]
    const running = calls.filter(c => c.startedAt !== null)
    const tools = running.filter(c => !isAgentTool(c.name))
    const composing = calls.find(c => c.startedAt === null)
    if (tools.length > 0) this.phase(a, 'tool', Math.max(...tools.map(c => c.startedAt!)))
    else if (composing) this.phase(a, 'composing', t)
    else if (running.length > 0) this.phase(a, 'waiting', t)
    a.status = a.doing.phase === 'waiting' ? 'waiting' : 'running'
  }

  /** An agent ended: its end goes into its parent's lines, with its answer's first sentence or why it failed. */
  private report(a: Notes, agent: string, status: 'finished' | 'failed' | 'stopped', text: string, t: number): void {
    this.said(a)
    a.calls.clear()
    a.heard = { status, at: t }
    this.phase(a, 'ended', t)
    this.line(this.notesOf(this.parentOf(agent), t), { t, kind: 'ended', agent, status, text: firstSentence(status === 'finished' ? text : (a.failure ?? status)) })
  }

  /** A message delivered into a loop. A teammate's word that it is idle puts it at rest. */
  private receive(a: Notes, from: string, text: string, t: number): void {
    let body = text
    try {
      const note = JSON.parse(text) as { type?: unknown; result?: unknown }
      if (note?.type === 'idle_notification') {
        body = typeof note.result === 'string' ? note.result : 'idle'
        const mate = [...this.listed.values()].find(l => l.name === from)
        if (mate) {
          const m = this.notesOf(mate.id, t)
          m.status = 'idle'
          this.phase(m, 'idle', t)
        }
      }
    } catch {}
    const said = firstSentence(gist(body))
    const last = a.lines.at(-1)
    // One message, delivered to the hook and then into the turn, is one line.
    if (last?.kind === 'message' && last.from === from && last.text === said) return
    this.line(a, { t, kind: 'message', from, text: said })
  }

  /** What a loop was asked: its brief, a task's notice, or the person's prompt to the main loop. */
  private brief(a: Notes, agent: string, text: string, t: number): void {
    const from = /<task-notification>/.test(text) ? 'task' : agent === 'main' ? 'user' : this.parentOf(agent)
    this.line(a, { t, kind: 'message', from, text: firstSentence(gist(text)) })
  }

  /** The text block in hand, ended: its prose becomes a said line. */
  private said(a: Notes): void {
    a.block = null
    if (a.head === '') return
    const text = said(a.head)
    a.head = ''
    if (text !== '') this.line(a, { t: a.headAt, kind: 'said', text })
  }

  private phase(a: Notes, phase: Phase, t: number): void {
    if (a.doing.phase !== phase) a.doing = { phase, since: t }
  }

  private line(a: Notes, line: Line): void {
    a.lines.push(line)
    if (a.lines.length > LINES) a.lines.splice(0, a.lines.length - LINES)
    a.text++
  }

  /** Whether an agent in the list taken last, whose loop runs in this process, is at work, so that its end, which
   * only the list says at once, is posted within a second. A teammate in a pane of its own is not counted: its own
   * process posts its work, and the list says it runs by what it last wrote, also after its pane closed. */
  get atWork(): boolean {
    for (const l of this.listed.values()) {
      const status = statusOf(l.status)
      if (l.kind !== 'pane' && (status === 'running' || status === 'waiting')) return true
    }
    return false
  }

  /** The rows of a post: the main loop's, then one for each agent in the list taken last, and for each agent that
   * list let go whose end the mod heard. A row carries its lines when they changed since a post last carried them,
   * when `want` names it, and while the list has let its agent go. Making the rows counts their lines as sent: a post
   * that fails is repaired by the app's answer to the next, which wants the lines it lacks. */
  statements(want: ReadonlySet<string>): Statement[] {
    const main = this.notes.get('main')!
    const { model, effort, tokens, window, startedAt } = this.own
    const rows: Statement[] = [{
      id: 'main', kind: 'main', parent: null, name: null, description: null, type: null, model, effort,
      context: contextOf(tokens, window), status: main.status, doing: this.doingOf(main), startedAt, endedAt: null,
      failure: null, text: main.text, ...(sendsLines(main, want.has('main')) ? { lines: copy(main.lines) } : {}),
    }]
    const parting = [...this.notes.values()].flatMap(a => (a.parting ? [a.parting] : []))
    for (const l of [...this.listed.values(), ...parting]) {
      const a = this.notes.get(l.id)
      const lines = a ? sendsLines(a, want.has(l.id) || a.parting === l) : want.has(l.id)
      const heard = a?.heard ?? null
      // Inside the agent.report hook the list still says the agent runs, and a headless session's list can let it go
      // just after without saying it ended: the end the mod heard is said then.
      const said = statusOf(l.status)
      const status = ended(said) || !heard ? said : heard.status
      const endedAt = ended(status) ? (heard?.at ?? l.lastAt ?? l.startedAt) : null
      const doing: Doing | null = endedAt !== null ? { phase: 'ended', since: endedAt, tool: null, writing: null } : a ? this.doingOf(a) : null
      rows.push({
        id: l.id, kind: l.kind, parent: l.parent, name: l.name, description: l.description, type: l.type,
        model: l.model, effort: l.effort, context: contextOf(l.tokens, l.window), status, doing, startedAt: l.startedAt,
        endedAt, failure: endedAt !== null ? (a?.failure ?? null) : null, text: a?.text ?? 0,
        ...(l.cost !== undefined ? { cost: l.cost } : {}), ...(lines ? { lines: copy(a?.lines ?? []) } : {}),
      })
    }
    return rows
  }

  private doingOf(a: Notes): Doing {
    const calls = [...a.calls.values()]
    const running = calls.filter(c => c.startedAt !== null && !isAgentTool(c.name))
    const shown = a.doing.phase === 'tool' ? running.sort((x, y) => y.startedAt! - x.startedAt!)[0]
      : a.doing.phase === 'composing' ? calls.find(c => c.startedAt === null) : undefined
    return {
      ...a.doing,
      tool: shown ? { name: shown.name, caption: shown.scan.caption(this.cwd, this.home), others: calls.length - 1 } : null,
      writing: a.doing.phase === 'writing' ? { head: first(clean(a.shown.head), HEAD), tail: a.shown.tail } : null,
    }
  }
}

function blank(parent: string | null, t: number): Notes {
  return {
    born: t, parent, status: 'idle', doing: { phase: 'idle', since: t }, lines: [], text: 0, sent: 0, heard: null, parting: null, failure: null,
    calls: new Map(), ran: new Map(), block: null, head: '', headAt: t, shown: { head: '', tail: '' },
  }
}

const contextOf = (tokens: number | null, window: number | null): Statement['context'] =>
  tokens !== null && window !== null ? { tokens, window } : null

const copy = (lines: Line[]): Line[] => lines.map(l => ({ ...l }))

/** Decides whether a row carries its loop's lines, and counts them as sent when it does: they changed since a post
 * last carried them, or `also`. */
function sendsLines(a: Notes, also: boolean): boolean {
  if (!also && a.text === a.sent) return false
  a.sent = a.text
  return true
}
