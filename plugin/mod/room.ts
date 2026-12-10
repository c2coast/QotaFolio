// The Room as one process of Claude Code sees it, pure: every agent's statement, from a stream of events.
//
// The hooks in register.ts turn what Claude Code hands them into Events and give each to `take`. The Room
// keeps each agent's phase, its caption, its lines and its answer, and marks the agents that changed, so
// that a post carries only those. It reads no clock and calls nothing: every event carries its time.
// A tool's start is the end of its block in the stream, and
// its end is the agent's next step, because the mod hooks no tool of Claude Code's.

import { CaptionScanner, LINES, clean, clip, firstSentence, fold, gist, isAgentTool, said } from './lines.ts'

import type { Chunk, Event, Kind, Line, Phase, Statement, Status } from './statement.ts'

export const KEEP_ENDED = 600_000 // an ended agent is kept ten minutes, as the app keeps it
const HEAD = 160 // the block in progress: its first characters, which the text shows
const TAIL = 400 // and its last, which a card shows
const SAID_READ = 1_200 // a block's start, kept for its said line
// An answer is sent whole up to this many characters, then cut with a sentence that says so. Thirty agents,
// each with its hundred lines and an answer this long, post 8 MB at the very most, and the hub takes a body
// of 32 MB: `Wire.bodyMost` in app/hub/Wire.swift.
export const ANSWER_MAX = 20_000

type Call = { id: string; name: string; scan: CaptionScanner; startedAt: number | null }

type Agent = Omit<Statement, 'lines' | 'context'> & {
  lines: Line[]
  tokens: number | null
  window: number | null
  dirty: boolean
  linesDirty: boolean
  calls: Map<number, Call> // this step's calls by block index, as they are typed and run
  ran: Map<string, Extract<Line, { kind: 'ran' }>> // the ran lines that wait for their result, by call id
  block: number | null // the text block in progress
  head: string // the block's start, for its said line
  headAt: number
  shown: { head: string; tail: string } // the block in progress, as the writing phase shows it
  ended: Extract<Line, { kind: 'ended' }> | null // its parent's line for its end
}

export class Room {
  private readonly agents = new Map<string, Agent>()
  cwd = ''
  home = ''

  constructor(t: number) {
    this.agents.set('main', blank({ id: 'main', kind: 'main', parent: null, t }))
  }

  /** Takes one event. Returns the calls of the agent's last step that ended with it, whose results the
   * agent's transcript now holds. */
  take(e: Event): string[] {
    const a = this.agents.get(e.agent)
    if (e.ev === 'spawn') {
      if (!a) this.spawn(e)
      return []
    }
    if (!a) return []
    a.dirty = true
    switch (e.ev) {
      case 'resume':
        a.status = 'running'
        a.endedAt = null
        this.phase(a, 'calling', e.t)
        this.brief(a, e.text, e.t)
        return []
      case 'turn':
        this.brief(a, e.text, e.t)
        return []
      case 'step':
        return this.step(a, e.model, e.effort, e.t)
      case 'chunk':
        this.chunk(a, e.chunk, e.t)
        return []
      case 'complete': {
        this.said(a)
        this.started(a, e.t)
        const ended = this.toolsEnd(a, e.t)
        a.answer = e.answer || a.answer
        a.status = 'idle'
        this.phase(a, 'idle', e.t)
        return ended
      }
      case 'report':
        this.report(a, e.status, e.text, e.t)
        return []
      case 'results':
        for (const r of e.results) {
          const line = a.ran.get(r.id)
          if (!line) continue
          Object.assign(line, fold(line.tool, r.text, r.isError))
          a.ran.delete(r.id)
          a.linesDirty = true
        }
        return []
      case 'failure': {
        a.failure = clip(clean(e.text), 400)
        const parent = this.agents.get(a.parent ?? '')
        if (a.ended && parent) {
          a.ended.text = firstSentence(e.text)
          parent.dirty = parent.linesDirty = true
        }
        return []
      }
      case 'window':
        a.window = e.window
        return []
      case 'compacting':
        this.phase(a, 'compacting', e.t)
        return []
      case 'compacted':
        if (!e.skipped) {
          if (e.after !== undefined) a.tokens = e.after
          this.line(a, { t: e.t, kind: 'compacted', text: 'context compacted', ...(e.before !== undefined ? { before: e.before } : {}), ...(e.after !== undefined ? { after: e.after } : {}) })
        }
        this.phase(a, a.status === 'idle' ? 'idle' : 'calling', e.t)
        return []
      case 'receive':
        this.receive(a, e.from, e.text, e.t)
        return []
    }
  }

  private spawn(e: Extract<Event, { ev: 'spawn' }>): void {
    const parent = this.agents.get(e.parent)
    // An Agent call's own dials, as its parent typed them: a teammate in a pane shows no step here.
    const asked = e.call ? [...(parent?.calls.values() ?? [])].find(c => c.id === e.call)?.scan.get('effort') : undefined
    const a = blank({ id: e.agent, kind: e.kind, parent: e.parent, t: e.t })
    Object.assign(a, { name: e.name, description: e.description, type: e.type, model: e.model, effort: asked || null })
    a.status = 'running'
    // A pane runs in a process of its own and streams nothing here: its own process posts it.
    this.phase(a, e.kind === 'pane' ? 'idle' : 'calling', e.t)
    this.agents.set(e.agent, a)
    this.brief(a, e.brief, e.t)
    if (parent) {
      parent.dirty = true
      this.line(parent, { t: e.t, kind: 'launched', agent: e.agent, text: clip(clean(e.description || e.name || e.type || e.agent), 160) })
    }
  }

  private step(a: Agent, model: string, effort: string | null, t: number): string[] {
    this.said(a)
    this.started(a, t)
    const ended = this.toolsEnd(a, t)
    a.model = model
    a.effort = effort ?? a.effort
    a.answer = null // a new step closes the turn that answer ended: an agent that ended takes none, and keeps it
    if (a.status !== 'running') {
      a.status = 'running'
      a.endedAt = null
    }
    this.phase(a, 'calling', t)
    return ended
  }

  private chunk(a: Agent, c: Chunk, t: number): void {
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
        if (a.head.length < SAID_READ) a.head += c.text.slice(0, SAID_READ - a.head.length)
        if (a.shown.head.length < HEAD * 2) a.shown.head += c.text.slice(0, HEAD * 2 - a.shown.head.length)
        a.shown.tail = (a.shown.tail + c.text).slice(-TAIL)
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
        // The context the next request carries: this request's whole input and its output, which is what
        // Claude Code's own tokenCount counts for an agent.
        if (u) a.tokens = (u.input_tokens ?? 0) + (u.cache_read_input_tokens ?? 0) + (u.cache_creation_input_tokens ?? 0) + (u.output_tokens ?? 0)
        if (u?.model) a.model = u.model
        return
      }
    }
  }

  /** The calls whose block has ended start to run: every one before `index`, or all of them. */
  private started(a: Agent, t: number, index = Infinity): void {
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
  private toolsEnd(a: Agent, t: number): string[] {
    const ended: string[] = []
    for (const call of a.calls.values()) {
      if (call.startedAt === null || isAgentTool(call.name)) continue
      const line: Extract<Line, { kind: 'ran' }> = { t: call.startedAt, kind: 'ran', tool: call.name, text: call.scan.caption(this.cwd, this.home), ms: t - call.startedAt }
      this.line(a, line)
      a.ran.set(call.id, line)
      ended.push(call.id)
    }
    a.calls.clear()
    return ended
  }

  /** The phase that the calls of this step make: one composing, else one running, else its own agents. */
  private place(a: Agent, t: number): void {
    const calls = [...a.calls.values()]
    const running = calls.filter(c => c.startedAt !== null)
    const tools = running.filter(c => !isAgentTool(c.name))
    const composing = calls.find(c => c.startedAt === null)
    if (tools.length > 0) this.phase(a, 'tool', Math.max(...tools.map(c => c.startedAt!)))
    else if (composing) this.phase(a, 'composing', t)
    else if (running.length > 0) this.phase(a, 'waiting', t)
    a.status = a.doing.phase === 'waiting' ? 'waiting' : 'running'
  }

  private report(a: Agent, status: 'finished' | 'failed' | 'stopped', text: string, t: number): void {
    this.said(a)
    a.calls.clear()
    a.status = status
    a.endedAt = t
    if (status === 'finished' && text) a.answer = text
    this.phase(a, 'ended', t)
    const parent = this.agents.get(a.parent ?? '')
    if (!parent) return
    a.ended = { t, kind: 'ended', agent: a.id, status, text: status === 'finished' ? firstSentence(a.answer ?? '') : (a.failure ?? status) }
    parent.dirty = true
    this.line(parent, a.ended)
  }

  /** A message delivered into a loop. A teammate's word that it is idle carries its final answer. */
  private receive(a: Agent, from: string, text: string, t: number): void {
    let body = text
    try {
      const note = JSON.parse(text) as { type?: unknown; result?: unknown }
      if (note?.type === 'idle_notification') {
        const mate = [...this.agents.values()].find(m => m.name === from && m.kind !== 'main')
        body = typeof note.result === 'string' ? note.result : 'idle'
        if (mate) {
          mate.dirty = true
          mate.status = 'idle'
          if (typeof note.result === 'string') mate.answer = note.result
          this.phase(mate, 'idle', t)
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
  private brief(a: Agent, text: string, t: number): void {
    const from = /<task-notification>/.test(text) ? 'task' : (a.parent ?? 'user')
    this.line(a, { t, kind: 'message', from, text: firstSentence(gist(text)) })
  }

  /** The text block in hand, ended: its prose becomes a said line. */
  private said(a: Agent): void {
    a.block = null
    if (a.head === '') return
    const text = said(a.head)
    a.head = ''
    if (text !== '') this.line(a, { t: a.headAt, kind: 'said', text })
  }

  private phase(a: Agent, phase: Phase, t: number): void {
    if (a.doing.phase !== phase) a.doing = { ...a.doing, phase, since: t }
  }

  private line(a: Agent, line: Line): void {
    a.lines.push(line)
    if (a.lines.length > LINES) a.lines.splice(0, a.lines.length - LINES)
    a.linesDirty = true
  }

  /** Whether an agent streams with no context window known yet. */
  lacksWindow(agent: string): boolean {
    return this.agents.get(agent)?.window === null
  }

  /** Whether any agent changed since the last post the app answered. */
  get changed(): boolean {
    for (const a of this.agents.values()) if (a.dirty) return true
    return false
  }

  /** Marks every agent changed, lines included: the app holds no seat for this session. */
  all(): void {
    for (const a of this.agents.values()) a.dirty = a.linesDirty = true
  }

  /** The statements of the agents that changed, each whole but for lines that did not change. Clears the
   * marks; `failed` puts them back. An agent ended more than ten minutes ago leaves. */
  statements(t: number): { statements: Statement[]; failed: () => void } {
    const out: Statement[] = []
    const sent: [Agent, boolean][] = []
    for (const a of this.agents.values()) {
      if (a.endedAt !== null && t - a.endedAt > KEEP_ENDED) {
        this.agents.delete(a.id)
        continue
      }
      if (!a.dirty) continue
      out.push(statement(a, this.cwd, this.home))
      sent.push([a, a.linesDirty])
      a.dirty = a.linesDirty = false
    }
    return {
      statements: out,
      failed: () => {
        for (const [a, lines] of sent) {
          a.dirty = true
          a.linesDirty ||= lines
        }
      },
    }
  }
}

function blank({ id, kind, parent, t }: { id: string; kind: Kind; parent: string | null; t: number }): Agent {
  return {
    id, kind, parent, name: null, description: null, type: null, model: null, effort: null,
    status: 'idle', doing: { phase: 'idle', since: t, tool: null, writing: null }, startedAt: t, endedAt: null,
    failure: null, answer: null, lines: [], tokens: null, window: null, dirty: true, linesDirty: true,
    calls: new Map(), ran: new Map(), block: null, head: '', headAt: t, shown: { head: '', tail: '' }, ended: null,
  }
}

function statement(a: Agent, cwd: string, home: string): Statement {
  const calls = [...a.calls.values()]
  const running = calls.filter(c => c.startedAt !== null && !isAgentTool(c.name))
  const shown = a.doing.phase === 'tool' ? running.sort((x, y) => y.startedAt! - x.startedAt!)[0]
    : a.doing.phase === 'composing' ? calls.find(c => c.startedAt === null) : undefined
  return {
    id: a.id, kind: a.kind, parent: a.parent, name: a.name, description: a.description, type: a.type,
    model: a.model, effort: a.effort,
    context: a.tokens !== null && a.window !== null ? { tokens: a.tokens, window: a.window } : null,
    status: a.status,
    doing: {
      phase: a.doing.phase,
      since: a.doing.since,
      tool: shown ? { name: shown.name, caption: shown.scan.caption(cwd, home), others: calls.length - 1 } : null,
      writing: a.doing.phase === 'writing' ? { head: clean(a.shown.head).slice(0, HEAD), tail: a.shown.tail } : null,
    },
    startedAt: a.startedAt, endedAt: a.endedAt, failure: a.failure, answer: a.answer && cut(a.answer),
    ...(a.linesDirty ? { lines: a.lines.map(l => ({ ...l })) } : {}),
  }
}

/** An answer as it is sent: its first ANSWER_MAX characters, never half of one, and the sentence that says it was cut. */
function cut(answer: string): string {
  if (answer.length <= ANSWER_MAX) return answer
  const end = /[\ud800-\udbff]/.test(answer[ANSWER_MAX - 1]!) ? ANSWER_MAX - 1 : ANSWER_MAX
  return `${answer.slice(0, end)}\n\n[The Room keeps the first ${ANSWER_MAX} characters of an answer, and this one has ${answer.length}.]`
}
