export const meta = {
  name: 'check-pages',
  description: 'Somebody who did not write a page reads it against the style, and a second look drops what was said wrongly',
  phases: [{ title: 'Read' }, { title: 'Confirm' }],
}

const FAULTS = {
  type: 'object',
  properties: { faults: { type: 'array', maxItems: 4, items: { type: 'object', properties: { line: { type: 'integer' }, says: { type: 'string' } }, required: ['line', 'says'] } } },
  required: ['faults'],
}
const VERDICT = { type: 'object', properties: { real: { type: 'boolean' }, why: { type: 'string' } }, required: ['real', 'why'] }

const branches = ['harbour', 'hill', 'north', 'old-town', 'west']
const found = await pipeline(
  branches,
  branch => agent(`Read the page of the branch ${branch} against style.md. Name each fault with its line.`, { label: `read:${branch}`, phase: 'Read', model: 'sonnet', effort: 'medium', schema: FAULTS }),
  (read, branch) => parallel(read.faults.map(fault => () =>
    agent(`Is this a fault of the page of ${branch}? Line ${fault.line}: ${fault.says}`, { label: `confirm:${branch}`, phase: 'Confirm', model: 'sonnet', effort: 'low', schema: VERDICT })
      .then(verdict => verdict.real ? fault : null))),
)
for (const fault of found.flat().filter(Boolean)) log(`Line ${fault.line}: ${fault.says}`)
