// Claude Code's own list of agents, `$.agent.list()`, as the mod reads it: each entry as a `Listed` of statement.ts, with
// only the words and the numbers that the app can read.

import { costOf } from './spent.ts'
import type { Listed } from './statement.ts'

export const LATEST = 4_102_444_800_000 // 1 January 2100, the latest time the app reads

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
export const count = (v: unknown): number | null => (Number.isInteger(v) && (v as number) >= 0 && (v as number) <= 1_000_000_000 ? (v as number) : null)
const time = (v: unknown): number | null => (typeof v === 'number' && v >= 0 && v <= LATEST ? Math.floor(v) : null)
