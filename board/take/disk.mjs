// The ground a body of work stands on: its folder as it is today. Every look at the disk that `take.mjs` makes goes through
// here, and from here to the host. Where the Mac has a git of its own, git says which files are the work's and what the
// repository once held. Where it has none, the folder is walked, and nothing is known of its history.
//
// This is also the one place that says what may be opened, whoever wrote the work:
//   - a page that was handed in, or that the work orders read (`grant`)
//   - what stands in the folder the work is about, or in the repository that holds that folder
//   - never a file whose name, or the name of what it leads to, is one that secrets go by
// Everything else has a name and a size, and a folder out there is not even listed because a page names it: its names are
// the person's, and macOS may ask him about it. What a page names there is looked up by its own name alone. What macOS refuses is kept in `refused`, because a folder that may not be read
// would pass for an empty one.
import * as path from '../path.mjs'
import { host } from '../host.mjs'

const SKIP = new Set(['.git', 'node_modules', '.build', 'DerivedData', '.venv', '__pycache__', '.DS_Store', 'Pods'])
export const BINARY = /\.(?:sqlite3?|db|png|jpe?g|gif|webp|pdf|mov|mp4|zip|gz|zst|bin|xcarchive|app|ttf|woff2?)$/i
/** What a person can do about a folder that macOS keeps from the program, in the words of System Settings. */
export const REFUSED = 'The person can allow it in System Settings, Privacy & Security, Files and Folders, for the app this runs in.'
/** The names that secrets go by. */
const SECRET = /^(?:\.env.*|.*\.(?:env|pem|p8|p12|pfx|key|kdbx|jks|keystore|mobileprovision|tfstate|keychain(?:-db)?)|id_.*|\.?(?:git-)?credentials.*|\.(?:netrc|npmrc|pypirc|pgpass|htpasswd)|_netrc|kubeconfig|auth\.json|hosts\.yml|client_secrets?.*\.json|\.?secrets?(?:\..+)?|passwords?\.(?:txt|csv|json|ya?ml)|service[-_]account.*\.json|recovery[-_ ]codes?.*)$/i
/** A word of a page that is such a name. The names that a word of code could be too are left out. */
export const SECRETISH = /(?:^|\/)(?:\.env[\w.-]*|\.netrc|[\w.-]+\.(?:env|pem|p8|p12|pfx))$/i
const secret = abs => SECRET.test(path.basename(abs))
// A repository's own settings can name programs for git to start, and this one may be a stranger's. These two name none.
const QUIET = ['-c', 'core.fsmonitor=false', '-c', 'log.showSignature=false']

const MOST = 300e6   // the characters of code that one reading looks through, about ten seconds of work

/**
 * Whether git may be asked about a repository. Its own settings can name files anywhere on the Mac for git to read, and a `.git`
 * that is a file can name another repository. Where they do, the folder is walked, and its history is not known.
 */
function isPlain(held) {
  const at = path.join(held, '.git'), text = (...p) => host.read(path.join(...p)) ?? '', place = path.guarded(held)
  let own = at
  if (!host.stat(at).dir) {
    const to = /^gitdir: (.+)$/m.exec(text(at))?.[1]; if (!to) return false
    own = path.resolve(held, to); const back = text(own, 'gitdir').trim()   // a worktree's folder names the worktree, and a submodule's says where it stands
    if (!(back && path.real(path.resolve(own, back)) === path.real(at)) && !/\bworktree\s*=/i.test(text(own, 'config'))) return false
  } else if (path.real(at) !== path.join(path.real(held), '.git')) return false
  const common = text(own, 'commondir').trim(), base = common ? path.resolve(own, common) : own
  if (/\[\s*include|\b(?:excludesfile|attributesfile)\s*=/i.test([text(base, 'config'), text(own, 'config.worktree')].join('\n'))) return false
  return !text(base, 'objects/info/alternates').split('\n').some(p => { const far = p && path.guarded(path.resolve(base, 'objects', p)); return far && far !== place })
}

export function openDisk({ root }) {
  const HOME = host.home, git = (...args) => host.git(root, [...QUIET, ...args])
  const real = path.real, under = (abs, top) => abs === top || abs.startsWith(top === '/' ? top : top + '/')
  // The ground is the nearest folder above the work that holds `.git`, and git has to name the same one: a repository's own
  // settings can call any folder of the Mac its top, and a folder can be made to pass for a repository.
  let held = root; while (!host.stat(path.join(held, '.git')) && held !== '/') held = path.dirname(held)
  const inGit = !path.isWide(root) && !path.isWide(held) && isPlain(held) && real(git('rev-parse', '--show-toplevel')?.trim() || '/') === real(held)
  const top = inGit ? held : root, ground = path.isWide(top) ? null : real(top)
  const inside = abs => abs === top || abs.startsWith(top + '/')
  const rel = abs => path.relative(top, abs)
  const granted = new Set(), refused = new Set()
  const may = s => !s.secret && ((ground && under(s.real, ground)) || granted.has(s.real))

  const listed = new Map()
  /** Whether a folder may be listed: on the ground, where the work orders it read or hands it in, and beside a page that was handed in. */
  const beside = new Set(), mayList = abs => { const at = real(abs); return Boolean(ground && under(at, ground)) || granted.has(at) || (beside.has(at) && !path.isWide(at) && !path.guarded(at)) }
  /** What was not looked through, in sentences, because it would pass for not being there. */
  const gaps = new Set()
  const entries = p => { if (!mayList(p)) return []; if (!listed.has(p)) { const all = path.entries(p); if (!all) refused.add(p); listed.set(p, (all ?? []).filter(e => !SKIP.has(e.name))) } return listed.get(p) }

  /** What stands at an absolute path, or null. `read` gives its text, or null when it may not be opened. */
  const seen = new Map()
  function look(abs) {
    abs = abs.length > 1 ? abs.replace(/\/+$/, '') : abs
    if (!seen.has(abs)) {
      const s = host.stat(abs); let text
      if (s?.refused) refused.add(abs)
      if (s) s.secret = secret(abs) || secret(s.real ?? abs)
      seen.set(abs, s && !s.refused ? {
        path: abs, secret: s.secret, dir: s.dir, bytes: s.size, closed: () => s.dir && !mayList(abs), names: () => entries(abs).map(e => e.name), may: () => may(s), grant: () => granted.add(s.real), handIn: () => { granted.add(s.real); if (!s.dir) beside.add(real(path.dirname(abs))) },
        read: () => { if (!may(s)) return null; if (text === undefined) { text = host.read(abs); if (text === null) refused.add(abs) } return text }
      } : null)
    }
    return seen.get(abs)
  }

  /** Every file of the folder the work is about, as paths from its top. Git leaves out what it ignores. */
  let all
  function files() {
    if (all) return all
    const out = new Set()
    if (path.isWide(root)) { gaps.add('The folder of this work is the home folder or holds it, so nothing was looked for in it. Name the folder the work is about as its root.'); return all = [] }
    const known = inGit ? git('ls-files', '-co', '--exclude-standard', '-z') : null   // nothing where git fails, and where it ignores the folder whole
    if (known) for (const f of known.split('\0')) { if (f) out.add(path.join(rel(root), f)) }
    else for (const f of path.walk(root, { list: entries, cut: () => gaps.add('The folder of this work holds more files than one reading looks through, so a file that is not found may be there.') })) out.add(rel(f))
    return all = [...out]
  }

  /** Did the repository once hold this, and lose it? Says by which commit, and what it became. */
  function lost(r) {
    if (!inGit || r.startsWith('..')) return null
    if (!went) {                                 // one pass over the history, newest first, for every path it ever lost
      went = new Map(); let by; const log = git('-c', 'core.quotePath=off', 'log', '--no-ext-diff', '--no-textconv', '--no-merges', '--diff-filter=DR', '-M', '--name-status', '--format=@%h %ad', '--date=format:%-d %B %Y', 'HEAD'); hasPast = log !== null
      for (const l of (log ?? '').split('\n')) {
        if (l[0] === '@') { const i = l.indexOf(' '); by = { hash: l.slice(1, i), day: l.slice(i + 1) }; continue }
        const [, from, to] = l.split('\t'); if (!from) continue
        for (const key of [from, '/' + path.basename(from)]) if (!went.has(key)) went.set(key, { ...by, path: from, to })
      }
    }
    const was = went.get(r) ?? (r.includes('/') ? null : went.get('/' + r))
    if (!was) return null
    const now = was.to && host.stat(path.join(top, was.to))
    return { ...was, became: now ? was.to : null }
  }
  let went, hasPast = inGit

  /** Where each word stands in the code: word → { n, at }. Prose is not code, so pages of text do not count. */
  function grep(words) {
    const out = new Map(), ends = new Map()        // the last part of each word, and the words that end in it
    for (const w of words) { const l = w.split('.').at(-1); ends.has(l) ? ends.get(l).push(w) : ends.set(l, [w]) }
    if (!words.length) return out
    let chars = 0; const closed = [], all = files()
    for (const [i, r] of all.entries()) {
      if (/\.(?:md|lock)$/.test(r) || BINARY.test(r)) continue
      if (chars > MOST) { gaps.add(`The code is larger than one reading looks through: the words of code that the work names were looked for in the first ${i} of ${all.length} files.`); break }
      const f = look(path.join(top, r)); if (!f || f.dir || f.bytes > 1e6) continue
      const text = f.read(); if (f.secret) closed.push(r); if (text === null || text.includes('\0')) continue
      chars += text.length
      for (const m of text.matchAll(/[\w$]+/g)) for (const w of ends.get(m[0]) ?? []) {
        const end = m.index + m[0].length, from = end - w.length
        if (w !== m[0] && (text.slice(from, end) !== w || /[\w$]/.test(text[from - 1] ?? ''))) continue
        const o = out.get(w); if (o) o.n++; else out.set(w, { n: 1, at: `${r}:${text.slice(0, from).split('\n').length}` })
      }
    }
    if (closed.length && words.some(w => !out.has(w))) gaps.add(`No word was looked for in ${closed.length === 1 ? 'a file whose name is one' : `${closed.length} files whose names are ones`} that secrets go by: ${closed.slice(0, 4).join(', ')}${closed.length > 4 ? ` and ${closed.length - 4} more` : ''}.`)
    return out
  }

  /** Every skill, command and agent type installed: name → where its page is. */
  let kit
  function crew() {
    if (kit) return kit
    kit = { skill: new Map(), agent: new Map() }
    const own = path.join(HOME, '.claude'), skip = (n, at) => SKIP.has(n) || at === own && ['projects', 'file-history', 'todos', 'shell-snapshots', 'research', 'debug', 'statsig', 'sessions'].includes(n)
    // The person's own links lead to skills he keeps elsewhere. A repository's links may not lead out of it. A link that is not
    // followed is the name of a skill all the same.
    const place = path.guarded(root), known = at => { const p = path.guarded(at); return !p || p === place }, wanted = (name, isFolder) => isFolder || name.endsWith('.md')
    for (const [base, enter] of [[path.join(HOME, '.claude'), known], [path.join(top, '.claude'), at => ground && under(real(at), ground)]]) for (const p of path.walk(base, { enter, skip, wanted, links: true, again: true, depth: 8 })) {
      const name = path.basename(p), up = path.basename(path.dirname(p)), own = name.slice(0, -3)
      if (up === 'skills' && !name.endsWith('.md')) { if (!kit.skill.has(name)) kit.skill.set(name, p) }
      else if (name === 'SKILL.md') { if (!kit.skill.has(up)) kit.skill.set(up, p) }
      else if (up === 'commands' && name.endsWith('.md')) kit.skill.set(own, p)
      else if (up === 'agents' && name.endsWith('.md') && !kit.agent.has(own)) kit.agent.set(own, p)
    }
    for (const a of ['general-purpose', 'Explore', 'Plan', 'claude', 'claude-code-guide', 'statusline-setup', 'fork']) kit.agent.set(a, 'built in')
    return kit
  }

  /** What macOS refused, each folder once and nothing beneath it. */
  const shut = () => [...refused].filter(p => ![...refused].some(q => p !== q && p.startsWith(q + '/')))

  return { root, top, home: HOME, refused, shut, gaps, hasPast: () => hasPast, inside, rel, look, files, lost, grep, crew }
}
