// What the mod says of an agent, as the contract with the app has it, and what it reads to say it. A post carries one
// Statement for the main loop and one for each agent in Claude Code's own list of agents: the whole Room, protocol 2,
// whose contract is the head of kit/room/Said.swift. The Room in room.ts makes them from Events, which register.ts and
// hub.ts make from what Claude Code hands the mod's hooks and from its list. A post also carries a TurnSaid for each turn
// that changed, which work.ts makes.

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

export type Doing = {
  phase: Phase
  since: number
  tool: { name: string; caption: string; others: number } | null
  writing: { head: string; tail: string } | null
}

/** What a post says of one agent: a row of the contract. `doing` is null for an agent the mod has heard nothing of,
 * as after it was loaded again. `text` counts the changes to its lines. `lines` is there in the post that first says
 * a change of them, and again when the app's last answer wanted them. */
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
  doing: Doing | null
  startedAt: number
  endedAt: number | null
  failure: string | null
  text: number
  cost?: number // dollars: the list entry's cost, there only when the entry says one
  resumed?: true // this copy of the mod heard Claude Code resume the agent: its start is that moment, and its cost is older
  lines?: Line[]
}

/** What a post says in `work` of one turn of a loop, whole each time: its totals so far, and what names it. A field that
 * may be missing is not known, or does not apply. work.ts makes it, and kit/engine/estimates/Run.swift says what each means. */
export type TurnSaid = {
  turn: string
  agent: string // `main` for the main loop, as in `parent`
  conversation: string
  parent?: string
  kind: Kind | 'workflow'
  type?: string
  workflow?: string
  background?: boolean
  opened?: 'launch' | 'message' | 'report' | 'person'
  whole: boolean
  model: string
  effort?: string
  startedAt: number
  endedAt: number
  outcome?: string // Claude Code's own word: answer, aborted, refusal or error
  requests: number
  first: number
  last: number
  input: number
  written5m: number
  written1h: number
  read: number
  output: number
  steps?: number
  firstRead: number
  lastOutput: number
  answerChars?: number
  parentAtStart?: number
  parentAtEnd?: number
  briefChars?: number
}

/** What the mod reads of one entry of Claude Code's list, `$.agent.list()`: who the agent is and in what state.
 * `status` is Claude Code's own word, which room.ts maps. `model` and `effort` are what the agent's last request
 * carried, else what it was set to. `lastAt` is when its last request went. */
export type Listed = {
  id: string
  kind: Exclude<Kind, 'main'>
  parent: string
  name: string | null
  description: string | null
  type: string | null
  status: string
  model: string | null
  effort: string | null
  tokens: number | null
  window: number | null
  startedAt: number
  lastAt: number | null
  cost?: number // dollars, as the entry says them; left out when it has none or the app cannot read it
}

/** What a request cost, as its stop says it. The two parts of the cache writes come together or not at all. */
export type Usage = {
  input_tokens?: number
  output_tokens?: number
  cache_read_input_tokens?: number
  cache_creation_input_tokens?: number
  ephemeral_5m_input_tokens?: number
  ephemeral_1h_input_tokens?: number
  model?: string
}

/** A chunk of a model's response, as `turn.step` streams it. */
export type Chunk =
  | { kind: 'text' | 'thinking'; index: number; text: string }
  | { kind: 'tool'; index: number; id: string; name: string }
  | { kind: 'input'; index: number; json: string }
  | { kind: 'stop'; usage?: Usage | null }

/** One thing that happened. `agent` is Claude Code's agent id, `main` for the main loop. `roster` is Claude Code's
 * list as the mod read it just before a post, and `answered` names the agents of a post the app answered. */
export type Event = { t: number } & (
  | { ev: 'roster'; agents: Listed[] }
  | { ev: 'answered'; agents: string[] }
  | { ev: 'spawn'; agent: string; parent: string; kind: Exclude<Kind, 'main'>; name: string | null; description: string | null; type: string | null; brief: string }
  | { ev: 'resume'; agent: string; text: string }
  | { ev: 'turn'; agent: string; text: string }
  | { ev: 'step'; agent: string; model: string; effort: string | null }
  | { ev: 'chunk'; agent: string; chunk: Chunk }
  | { ev: 'complete'; agent: string }
  | { ev: 'report'; agent: string; status: 'finished' | 'failed' | 'stopped'; text: string }
  | { ev: 'results'; agent: string; results: { id: string; text: string; isError: boolean }[] }
  | { ev: 'failure'; agent: string; text: string }
  | { ev: 'window'; agent: 'main'; window: number }
  | { ev: 'compacting'; agent: string }
  | { ev: 'compacted'; agent: string; before?: number; after?: number; skipped: boolean }
  | { ev: 'receive'; agent: string; from: string; text: string }
)
