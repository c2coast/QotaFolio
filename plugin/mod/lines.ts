// What an agent's lines are made of, pure: a call's caption read while it is typed, a block's prose as a
// person reads it, and a tool's result folded to a count or a status. No output is ever kept.

export const LINES = 100 // the last lines kept for each agent
const CAPTION_MAX = 160 // a caption as it is typed, and as it is kept
const SAID_MAX = 400 // a said line: the block's first characters, cut at its last sentence end
const SENTENCE_MAX = 240
const READ = 2_000 // the start of a text that a sentence is looked for in

/** The argument that names a call, for each tool, in the order it is preferred: what Claude Code shows
 * beside the tool's name. A tool not listed is named by the first of ANY it has. */
const KEYS: Record<string, readonly string[]> = {
  Bash: ['description', 'command'],
  PowerShell: ['description', 'command'],
  Read: ['file_path'],
  Write: ['file_path'],
  Edit: ['file_path'],
  MultiEdit: ['file_path'],
  NotebookEdit: ['notebook_path'],
  Grep: ['pattern'],
  Glob: ['pattern'],
  Agent: ['description', 'name'],
  Task: ['description', 'name'],
  WebFetch: ['url'],
  WebSearch: ['query'],
  Skill: ['skill'],
  SendMessage: ['to'],
  ToolSearch: ['query'],
  TaskStop: ['task_id'],
  TaskOutput: ['task_id'],
  Monitor: ['description', 'command'],
  LSP: ['operation'],
}
const ANY = ['description', 'query', 'name', 'path', 'file_path', 'url', 'command', 'prompt']
/** An Agent call's dials, read beside its caption: a teammate in a pane shows no step to its lead. */
const DIALS = ['effort']

export const isAgentTool = (tool: string): boolean => tool === 'Agent' || tool === 'Task'

/** Text on one line: control characters out, white space collapsed. */
export function clean(text: string): string {
  return text.replace(/[\u0000-\u001f\u007f-\u009f\u2028\u2029]+/g, ' ').replace(/\s+/g, ' ').trim()
}

/** A text's first `max` units, never half of a pair: an emoji is two units, and half of one is a string the
 * app's JSON decoder refuses. Every cut of a text in the mod is this or `last`. */
export function first(text: string, max: number): string {
  const end = /[\ud800-\udbff]/.test(text[max - 1] ?? '') && max < text.length ? max - 1 : max
  return text.slice(0, end)
}

/** A text's last `max` units, never half of a pair. */
export function last(text: string, max: number): string {
  const start = Math.max(text.length - max, 0)
  return text.slice(/[\udc00-\udfff]/.test(text[start] ?? '') && start > 0 ? start + 1 : start)
}

export function clip(text: string, max: number): string {
  return text.length > max ? `${first(text, max - 1).trimEnd()}…` : text
}

/** A path as a person reads it: inside the session's folder relative to it, under the home folder with ~. */
export function shortPath(path: string, cwd: string, home: string): string {
  if (cwd && path.startsWith(`${cwd}/`)) return path.slice(cwd.length + 1)
  if (home && path.startsWith(`${home}/`)) return `~${path.slice(home.length)}`
  return path
}

const isPathKey = (key: string): boolean => key === 'file_path' || key === 'notebook_path' || key === 'path'

/**
 * Reads a call's naming argument out of its JSON while the model is still typing it, without parsing: one
 * pass over each piece as it arrives, in constant memory, so a call has its caption before it runs. Only
 * the top-level keys the tool names are read.
 */
export class CaptionScanner {
  private readonly keys: readonly string[]
  private readonly wanted: readonly string[]
  private depth = 0
  private inString = false
  private escape = 0 // 0 none; 1 after a backslash; 2 inside \uXXXX
  private hex = ''
  private isKey = false
  private expectKey = true
  private key = ''
  private capture: string | undefined
  private value = ''
  private readonly found = new Map<string, string>()

  constructor(tool: string) {
    this.keys = KEYS[tool] ?? ANY
    this.wanted = isAgentTool(tool) ? [...this.keys, ...DIALS] : this.keys
  }

  /** The best caption so far: the most preferred key with a value, a path shortened. */
  caption(cwd: string, home: string): string {
    for (const key of this.keys) {
      const value = this.get(key)
      if (value) return clip(clean(isPathKey(key) ? shortPath(value, cwd, home) : value), CAPTION_MAX)
    }
    return ''
  }

  /** One top-level string argument, as far as it has been typed. */
  get(key: string): string | undefined {
    return key === this.capture ? this.value : this.found.get(key)
  }

  feed(json: string): void {
    for (let i = 0; i < json.length; i++) {
      const c = json[i]!
      if (this.inString) {
        this.inStringChar(c)
        continue
      }
      if (c === '"') {
        this.inString = true
        this.isKey = this.depth === 1 && this.expectKey
        if (this.isKey) this.key = ''
        else if (this.depth === 1 && this.wanted.includes(this.key) && !this.found.has(this.key)) {
          this.capture = this.key
          this.value = ''
        }
      } else if (c === '{' || c === '[') {
        this.depth++
        if (this.depth === 1) this.expectKey = true
      } else if (c === '}' || c === ']') {
        this.depth--
      } else if (this.depth === 1 && c === ':') {
        this.expectKey = false
      } else if (this.depth === 1 && c === ',') {
        this.expectKey = true
      }
    }
  }

  private inStringChar(c: string): void {
    if (this.escape === 1) {
      this.escape = 0
      if (c === 'u') {
        this.escape = 2
        this.hex = ''
        return
      }
      this.append(c === 'n' || c === 't' || c === 'r' ? ' ' : c === 'b' || c === 'f' ? '' : c)
      return
    }
    if (this.escape >= 2) {
      this.hex += c
      if (this.hex.length === 4) {
        this.escape = 0
        const code = parseInt(this.hex, 16)
        this.append(Number.isNaN(code) ? '' : String.fromCharCode(code))
      }
      return
    }
    if (c === '\\') {
      this.escape = 1
      return
    }
    if (c === '"') {
      this.inString = false
      if (this.isKey) {
        this.isKey = false
        return
      }
      if (this.capture !== undefined) {
        this.found.set(this.capture, this.value)
        this.capture = undefined
        this.value = ''
      }
      return
    }
    this.append(c)
  }

  private append(c: string): void {
    if (this.isKey) {
      if (this.key.length < 64) this.key += c
      return
    }
    if (this.capture !== undefined && this.value.length < CAPTION_MAX * 4) this.value += c
  }
}

// Markdown's own marks, and nothing else. A mark goes only where markdown would read it as one: a heading's,
// a quote's or a list item's at a line's start, followed by a space; emphasis and code as a matched pair at
// a word's edges. Identifiers, paths, numbers and lone signs stay as written.
const FENCE = /```[\s\S]*?(?:```|$)/g
const LINE_MARK = /^[ \t]*(?:#{1,6}[ \t]+|(?:>[ \t]+)+|[-*+][ \t]+)/gm
const CODE = /`([^`\n]+)`/g
const LINK = /\[([^\]\n]+)\]\([^)\s]+\)/g
const PAIR = /(^|[\s(\[{"'“‘])(\*\*|__|~~|\*|_)(\S(?:[^\n]*?\S)?)\2(?=$|[\s)\]}"'”’,;:!?]|[.…](?:\s|$))/g
const SENTENCE_END = /[.!?…](?=\s|$)/g

/** Text without its markdown marks: code spans keep their characters, emphasis its words, a link its
 * text; a fenced block goes, being code and no sentence. */
export function unmark(text: string): string {
  const spans: string[] = []
  let out = text
    .replace(FENCE, ' ')
    .replace(LINE_MARK, '')
    .replace(CODE, (_, code: string) => `${spans.push(code) - 1}`)
    .replace(LINK, '$1')
  for (let i = 0; i < 3; i++) {
    const next = out.replace(PAIR, '$1$3')
    if (next === out) break
    out = next
  }
  return out.replace(/(\d+)/g, (_, i: string) => spans[Number(i)] ?? '')
}

/** A text's start as one clean line, its marks gone. */
const flat = (text: string): string => clean(unmark(first(text.replace(FENCE, ' ').trimStart(), READ)))

/** The first sentence of a text, as one clean line: what an `ended` line says of an answer. */
export function firstSentence(text: string, max = SENTENCE_MAX): string {
  const line = flat(text)
  const end = line.search(/[.!?…](\s|$)/)
  return clip(end === -1 ? line : line.slice(0, end + 1), max)
}

/** What a `said` line holds: the block's first 400 characters, cut at the last sentence end among them. */
export function said(text: string): string {
  const line = flat(text)
  if (line.length <= SAID_MAX) return line
  const head = first(line, SAID_MAX)
  let cut = -1
  for (const m of head.matchAll(SENTENCE_END)) cut = m.index
  return cut === -1 ? clip(line, SAID_MAX) : head.slice(0, cut + 1)
}

/** What a delivered message says, without the envelope Claude Code wraps it in: a task notification's
 * summary, else the text with its tags gone. */
export function gist(text: string): string {
  const summary = /<summary>([\s\S]*?)<\/summary>/.exec(text)?.[1]
  return (summary ?? text).replace(/<\/?[a-z][a-z-]*(?:\s[^<>]*)?>/gi, ' ')
}

const count = (text: string): number => (text === '' ? 0 : text.replace(/\n$/, '').split('\n').length)
const plural = (n: number, one: string, many = `${one}s`): string => `${n} ${n === 1 ? one : many}`

/**
 * A tool's result folded to a count or a status, from what the agent's transcript keeps of it: the
 * result's text, and whether it was an error. Never the output itself.
 */
export function fold(tool: string, text: string, isError: boolean): { result: string; ok: boolean } {
  if (isError) {
    const code = /exit code (\d+)/i.exec(text)
    if (code) return { result: `exit ${code[1]}`, ok: false }
    if (/denied|refused|rejected|doesn't want/i.test(text)) return { result: 'refused', ok: false }
    if (/interrupted/i.test(text)) return { result: 'interrupted', ok: false }
    return { result: 'error', ok: false }
  }
  switch (tool) {
    case 'Bash':
    case 'PowerShell':
      if (/running in (the )?background/i.test(text)) return { result: 'in the background', ok: true }
      return { result: `exit 0 · ${plural(/^\((Bash|PowerShell) completed with no output\)$/.test(text) ? 0 : count(text), 'line')}`, ok: true }
    case 'Read': {
      // Claude Code numbers each line and shows the empty line after a file's last newline as `N\t`.
      const n = count(text) - (/\n\s*\d+\t$/.test(text) ? 1 : 0)
      return { result: plural(Math.max(n, 0), 'line'), ok: true }
    }
    case 'Grep':
    case 'Glob': {
      const found = /^Found (\d+) (file|line|match)/i.exec(text)
      if (found) return { result: plural(Number(found[1]), found[2]!.toLowerCase(), found[2] === 'match' ? 'matches' : undefined), ok: true }
      if (/^No (files|matches) found/i.test(text)) return { result: plural(0, 'file'), ok: true }
      return { result: tool === 'Glob' ? plural(count(text), 'file') : plural(count(text), 'line'), ok: true }
    }
    default:
      return { result: 'done', ok: true }
  }
}
