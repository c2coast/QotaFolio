// Finding QotaFolio's own `qota`, the one door the plugin has into the app. The app's rule: the link at
// ~/.local/bin/qota leads to a `qota` inside an app's bundle, and nothing else is run.

export const WAIT_MS = 4000
/** What any `qota` verb says when the app's command did not answer within its wait. */
export const TOO_SLOW = `QotaFolio did not answer within ${WAIT_MS / 1000} seconds.`

/** The words of one who asks the app, for the sentences that say why there is no answer: what then cannot be done, how
 * a failure begins, and what to do once QotaFolio is open. */
export type Words = { cannot: string; failed: string; again: string }

export const notInstalled = (words: Words): string =>
  `QotaFolio is not installed, or it has not been opened since it was installed. Open QotaFolio once, then ${words.again}.`
const notOurs = (words: Words): string => `~/.local/bin/qota is not QotaFolio's command, so ${words.cannot}.`

/** The `qota` the link leads to, or the sentence that says why there is none. */
async function findQota($: any, words: Words): Promise<{ qota: string } | { refused: string }> {
  const home = await $.env.get('HOME')
  if (!home) return { refused: notInstalled(words) }
  // A missing path rejects, and a dangling link answers with no realPath.
  const found = await $.fs.stat(`${home}/.local/bin/qota`, { resolve: true }).catch(() => undefined)
  const qota: string | undefined = found?.realPath
  if (qota === undefined) return { refused: notInstalled(words) }
  if (!qota.endsWith('.app/Contents/MacOS/qota')) return { refused: notOurs(words) }
  return { qota }
}

/** A launch, the `usage` tool's `agents`, as the words after `usage`: each group's count, model, effort and, when it
 * has one, minutes. Kit's `FanOut` is the one parser and the one validator, so nothing is checked here: whatever
 * was sent becomes words, and `qota` says what is wrong with them. No launch gives no word. */
export function launchWords(agents: unknown): string[] {
  if (agents === undefined || agents === null) return []
  if (!Array.isArray(agents)) return [wordOf(agents)]
  return agents.flatMap((group: any) =>
    typeof group === 'object' && group !== null
      ? [group.count, group.model, group.effort, ...(group.minutes == null ? [] : [group.minutes])].map(wordOf)
      : [wordOf(group)],
  )
}

/** A value as one word. A field that is not there, or a string that would give no word, reads `missing`, so that
 * the word after it is not read in its place. */
function wordOf(value: unknown): string {
  if (value === undefined || value === null) return 'missing'
  if (typeof value !== 'string') return JSON.stringify(value)
  return /[^\s,]/.test(value) ? value : 'missing'
}

/** What one `qota <verb>`, with the words `after` it, printed, or the one sentence that says why it printed nothing. */
export async function runQota(
  $: any,
  verb: string,
  words: Words,
  env: Record<string, string> = {},
  after: string[] = [],
): Promise<{ out: string } | { refused: string }> {
  const found = await findQota($, words)
  if ('refused' in found) return found
  let answer: { exitCode: number; stdout: string; stderr: string }
  try {
    answer = await $.process.run([found.qota, verb, ...after], { timeoutMs: WAIT_MS, env })
  } catch (err: any) {
    // Claude Code 2.1.334 rejects both with a HooksError and no code; only its message tells them apart:
    // "... aborted: still running after 4000ms" and "... failed to start: EACCES: permission denied, ...".
    const message = String(err?.message ?? err)
    if (/aborted: still running after/.test(message)) return { refused: TOO_SLOW }
    return { refused: `${words.failed}: ${message.split('failed to start: ').pop()!.split('\n')[0]}` }
  }
  if (answer.exitCode !== 0) {
    const said = answer.stderr.split('\n')[0]!.trim()
    return { refused: `${words.failed}: ${said || `qota ended with exit code ${answer.exitCode}.`}` }
  }
  return { out: answer.stdout }
}
