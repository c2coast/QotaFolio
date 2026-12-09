// QotaFolio's plugin. It does two things and nothing else: it registers one tool, `usage`, whose
// answer is what the app's `qota usage` prints, and it adds one fixed sentence to the end of the
// Agent tool's description. It holds no other hook, writes no file and sends no request.
// checks/plugin.test.mjs holds that promise.

export const SENTENCE =
  "Before you launch two or more agents, call the `usage` tool first. It shows how much each of the user's accounts has left, and a launch that does not fit stops at the limit."

export const DESCRIPTION =
  "Shows how much usage each of the user's AI accounts has left, from the QotaFolio app: each limit's " +
  'percent used, when it resets, the forecast, and how old the reading is. Read it before work that ' +
  'will spend a lot, such as launching several agents, and when the user asks which account has room.'

export const TOOL = 'mcp__qotafolio__usage'
export const WAIT_MS = 4000

export const NOT_INSTALLED =
  'QotaFolio is not installed, or it has not been opened since it was installed. Open QotaFolio once, then ask again.'
export const TOO_SLOW = `QotaFolio did not answer within ${WAIT_MS / 1000} seconds.`

/** The tool's text: what `qota usage` printed, or the one sentence that says why there is none.
 * The app keeps `~/.local/bin/qota` pointed at its own `qota`; this is the only path tried. */
export async function usageText($: any): Promise<string> {
  const home = await $.env.get('HOME')
  const qota = `${home}/.local/bin/qota`
  if (!home || !(await $.fs.exists(qota))) return NOT_INSTALLED
  let answer: { exitCode: number; stdout: string; stderr: string }
  try {
    answer = await $.process.run([qota, 'usage'], { timeoutMs: WAIT_MS })
  } catch (err: any) {
    // Claude Code 2.1.334 rejects both with a HooksError and no code; only its message tells them apart:
    // "... aborted: still running after 4000ms" and "... failed to start: EACCES: permission denied, ...".
    const message = String(err?.message ?? err)
    if (/aborted: still running after/.test(message)) return TOO_SLOW
    const reason = message.split('failed to start: ').pop()!.split('\n')[0]
    return `QotaFolio could not read the usage: ${reason}`
  }
  if (answer.exitCode !== 0) {
    return `QotaFolio could not read the usage: ${answer.stderr.split('\n')[0]}`
  }
  return answer.stdout
}

export function register(on: any) {
  on('session.start', async ($: any, e: any, next: any) => {
    await $.tool.register({
      name: 'usage',
      description: DESCRIPTION,
      inputSchema: { type: 'object', properties: {} },
      isReadOnly: true,
      isConcurrencySafe: true,
      searchHint: 'usage limits accounts plan quota left resets forecast',
    })
    return next(e)
  })

  on('tool.call', { tool: TOOL }, async ($: any) => ({ result: await usageText($) }))

  // Appended on the way out, so it lands on whatever text the engine and the mods beneath wrote.
  on('tool.describe', { tool: 'Agent' }, async ($: any, e: any, next: any) => {
    const described = await next(e)
    return { ...described, description: `${described.description}\n\n${SENTENCE}` }
  })
}
