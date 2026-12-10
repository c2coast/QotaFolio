// What the mod says of an agent, as the contract with the app has it, and what it reads to say it. A post
// carries one Statement for each agent that changed. The Room in room.ts makes them from Events, which
// register.ts makes from what Claude Code hands its hooks.

export type Phase = 'calling' | 'thinking' | 'writing' | 'composing' | 'tool' | 'waiting' | 'compacting' | 'idle' | 'ended'
export type Status = 'running' | 'waiting' | 'idle' | 'finished' | 'failed' | 'stopped'
export type Kind = 'main' | 'subagent' | 'teammate' | 'pane'

export type Line =
  | { t: number; kind: 'said'; text: string }
  | { t: number; kind: 'ran'; tool: string; text: string; result?: string; ok?: boolean; ms?: number }
  | { t: number; kind: 'launched'; agent: string; text: string }
  | { t: number; kind: 'ended'; agent: string; status: Status; text: string }
  | { t: number; kind: 'message'; from: string; text: string }
  | { t: number; kind: 'compacted'; text: string; before?: number; after?: number }

/** What a post says of one agent: the contract's statement. `lines` left out means as they were. */
export type Statement = {
  id: string
  kind: Kind
  parent: string | null
  name: string | null
  description: string | null
  type: string | null
  model: string | null
  effort: string | null
  context: { tokens: number; window: number } | null
  status: Status
  doing: {
    phase: Phase
    since: number
    tool: { name: string; caption: string; others: number } | null
    writing: { head: string; tail: string } | null
  }
  startedAt: number
  endedAt: number | null
  failure: string | null
  answer: string | null
  lines?: Line[]
}

export type Usage = { input_tokens?: number; output_tokens?: number; cache_read_input_tokens?: number; cache_creation_input_tokens?: number; model?: string }

/** A chunk of a model's response, as `turn.step` streams it. */
export type Chunk =
  | { kind: 'text' | 'thinking'; index: number; text: string }
  | { kind: 'tool'; index: number; id: string; name: string }
  | { kind: 'input'; index: number; json: string }
  | { kind: 'stop'; usage?: Usage | null }

/** One thing that happened to an agent. `agent` is Claude Code's agent id, `main` for the main loop. */
export type Event = { t: number } & (
  | { ev: 'spawn'; agent: string; parent: string; kind: Exclude<Kind, 'main'>; name: string | null; description: string | null; type: string | null; model: string | null; call: string | null; brief: string }
  | { ev: 'resume'; agent: string; text: string }
  | { ev: 'turn'; agent: string; text: string }
  | { ev: 'step'; agent: string; model: string; effort: string | null }
  | { ev: 'chunk'; agent: string; chunk: Chunk }
  | { ev: 'complete'; agent: string; answer: string }
  | { ev: 'report'; agent: string; status: 'finished' | 'failed' | 'stopped'; text: string }
  | { ev: 'results'; agent: string; results: { id: string; text: string; isError: boolean }[] }
  | { ev: 'failure'; agent: string; text: string }
  | { ev: 'window'; agent: string; window: number }
  | { ev: 'compacting'; agent: string }
  | { ev: 'compacted'; agent: string; before?: number; after?: number; skipped: boolean }
  | { ev: 'receive'; agent: string; from: string; text: string }
)
