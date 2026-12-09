// What Claude sees of the plugin: the usage tool's text in each case the platform allows, and the
// one sentence at the end of whatever the Agent tool's description already says.
import { describe, expect, test } from 'claude-code/testing'
import { SENTENCE } from '../mod/register.ts'

const TOOL = 'mcp__qotafolio__usage'

/** The Mac beneath the plugin: the plugin's real folder, whether qota is there, and how it answers. */
function mac(on: any, qota: { present?: boolean; answer?: object; rejects?: boolean } = {}) {
  const ran: string[][] = []
    on('fs.exists', async () => ({ value: qota.present ?? true }))
  on('process.run', async ($: unknown, e: { argv: string[] }) => {
    ran.push(e.argv)
    if (qota.rejects) throw new Error('still running at the timeout')
    return { value: qota.answer ?? { exitCode: 0, stdout: 'A  week 42% used\n', stderr: '' } }
  })
  on('env.get', async () => ({ value: '/Users/someone' }))
  return ran
}

describe('the usage tool', () => {
  test("answers with qota's text, through the one link", async ($, on) => {
    const ran = mac(on)
    const answer = await $.tool.call({ tool: TOOL } as never)
    expect(answer).toEqual({ result: 'A  week 42% used\n' })
    expect(ran).toEqual([['/Users/someone/.local/bin/qota', 'usage']])
  })

  test('says QotaFolio is not installed when the link is missing', async ($, on) => {
    mac(on, { present: false })
    const answer = (await $.tool.call({ tool: TOOL } as never)) as { result: string }
    expect(answer.result).toMatch(/^QotaFolio is not installed/)
  })

  test("says why when qota fails, in qota's own words", async ($, on) => {
    mac(on, { answer: { exitCode: 3, stdout: '', stderr: 'qota: the store cannot be read\n' } })
    const answer = (await $.tool.call({ tool: TOOL } as never)) as { result: string }
    expect(answer.result).toBe('QotaFolio could not read the usage: qota: the store cannot be read')
  })

  test('says QotaFolio did not answer when qota outlives the wait', async ($, on) => {
    mac(on, { rejects: true })
    const answer = (await $.tool.call({ tool: TOOL } as never)) as { result: string }
    expect(answer.result).toMatch(/^QotaFolio did not answer within 4 seconds/)
  })
})

describe('the Agent tool', () => {
  test('ends with the one sentence, after whatever it already says', async ($, on) => {
    on('tool.describe', async ($$: unknown, e: { description: string }) => ({ description: e.description }))
    const described = (await $.tool.describe({ tool: 'Agent', description: 'Launch a new agent.', provider: { plugin: 'engine', tier: 'core' } } as never)) as { description: string }
    expect(described.description).toBe(`Launch a new agent.\n\n${SENTENCE}`)
  })
})
