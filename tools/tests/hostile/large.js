// It calls a child by a name of five million letters, which the page would say.
export const meta = { name: 'large', description: 'a name without an end' }
await workflow('x'.repeat(5e6))
