// What the session and each agent have cost, in dollars, as Claude Code says it. The post carries three fields of it,
// each only when known: `session.cost`, the dollars of the present conversation; `session.conversation`, the id of
// that conversation; and `cost` on an agent's row, from the list's entry. The app keeps a record of what agents cost
// from them (kit/room/Spent.swift holds the rule). A cost is a running total that starts over where Claude Code
// clears the conversation or swaps it for a stored one, so the post says which conversation the total is of, and the
// app takes differences. The mod takes none.

/** The most a cost may be, in dollars. The app reads a cost from 0 to this, and anything else as not said. */
const MOST = 1_000_000

/** A cost in dollars as the app reads it: a finite number from 0 to 1,000,000, else none. */
export function costOf(v: unknown): number | null {
  return typeof v === 'number' && Number.isFinite(v) && v >= 0 && v <= MOST ? v : null
}

/** What the session has spent as of now: the dollars of its present conversation and that conversation's id. Both
 * are read just after Claude Code's list, so that the agents' costs and the total are of nearly the same moment. A
 * session whose usage does not say a cost, or whose id cannot be read, says nothing: the id goes only with the cost. */
export async function spentOf($: any): Promise<{ cost?: number; conversation?: string }> {
  const [usage, id] = await Promise.all([$.session.usage().catch(() => undefined), $.session.id().catch(() => undefined)])
  const cost = costOf(usage?.cost?.usd)
  return cost !== null && typeof id === 'string' && id !== '' ? { cost, conversation: id } : {}
}
