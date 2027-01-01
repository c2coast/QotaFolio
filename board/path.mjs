// Paths as text, on a Mac: what `node:path` does. And the one walk over the host's folders, with a glob beside it.
import { host } from './host.mjs'

export function normalize(p) {
  const out = [], rooted = p.startsWith('/')
  for (const part of p.split('/')) { if (!part || part === '.') continue; if (part === '..' && out.length && out.at(-1) !== '..') out.pop(); else if (part !== '..' || !rooted) out.push(part) }
  const s = out.join('/') + (out.length && p.endsWith('/') ? '/' : '')
  return rooted ? '/' + s : s || (p.endsWith('/') ? './' : '.')
}
export const isAbsolute = p => p.startsWith('/')
export const join = (...ps) => normalize(ps.filter(Boolean).join('/') || '.')
export const resolve = (...ps) => { let at = ''; for (const p of [host.cwd, ...ps]) if (p) at = isAbsolute(p) ? p : `${at}/${p}`; const n = normalize(at); return n.length > 1 ? n.replace(/\/$/, '') : n }
export const basename = p => p.endsWith('/') ? basename(p.replace(/\/+$/, '')) : p.slice(p.lastIndexOf('/') + 1)
export const dirname = p => { const m = /^(.*?)\/+[^/]+\/*$/s.exec(p); return m ? m[1] || '/' : p.startsWith('/') ? '/' : '.' }
export const extname = p => /[^/](\.[^./]*)\/*$/.exec(p)?.[1] ?? ''
export function relative(from, to) {
  const a = resolve(from).split('/').filter(Boolean), b = resolve(to).split('/').filter(Boolean); let i = 0; while (i < a.length && a[i] === b[i]) i++
  return [...a.slice(i).map(() => '..'), ...b.slice(i)].join('/')
}

/** A folder's entries by name: { name, dir, link }, or null when it may not be read. The host gives each as one word, its kind before its name. */
export const entries = at => host.list(at)?.map(e => ({ name: e.slice(1), dir: e[0] === '/', link: e[0] === '@' })) ?? null

/** Where a path leads, with every link followed. The disk that holds a person's files is also mounted at a second place, and a path through there is given as the one he knows. */
export const real = at => (host.stat(at)?.real ?? at).replace(/^\/System\/Volumes\/Data(?=\/|$)/, '') || '/'
const holds = (top, p) => p === top || p.startsWith(top === '/' ? top : top + '/')
let known = {}
const home = () => (known.of === host.home ? known : known = { of: host.home, real: real(host.home) }).real

/** Whether a folder is the home folder or holds it. Nothing walks such a folder, because that would open every folder that macOS guards. */
export const isWide = at => { at = at.replace(/(.)\/+$/, '$1'); return holds(at, host.home) || holds(real(at), home()) }

/** The guarded place that a path lies in, or null: a folder of the home that macOS asks the person about before a program lists it, or that holds what other apps keep of his, and another volume. */
const GUARDED = /^(?:Desktop|Documents|Downloads|Library|Movies|Music|Pictures|Public|\.Trash)$/i
export function guarded(at) {
  const p = real(at), top = home(), parts = (holds(top, p) ? p.slice(top.length) : '').split('/')
  return GUARDED.test(parts[1] ?? '') ? `${top}/${parts[1]}` : /^\/Volumes\/[^/]+/.exec(p)?.[0] ?? null
}

/**
 * The files under a folder, each by its path. It never goes into the home folder or above it, and only where `enter` lets it. A link
 * to a folder is followed where `links` says so, and one that is not followed is given as a file is. It goes into each real folder
 * once, or with `again` by every way that leads there, and never into one that it stands in, so links that go round end. Only files
 * that are `wanted` are given and counted: it stops after `most` of them, or after ten times as many entries in all, and calls `cut`
 * when that or `depth` left something out.
 */
export function* walk(top, { enter = () => true, links = false, again = false, skip = () => false, wanted = () => true, list = entries, cut = () => {}, most = 20000, depth = 12 } = {}) {
  const been = new Set(); let files = 0, all = 0
  function* go(at, left, above) {
    const there = real(at); if ((again ? above : been).has(there) || isWide(at)) return
    been.add(there); const on = again ? new Set([...above, there]) : above
    for (const e of list(at) ?? []) {
      if (files >= most || ++all > 10 * most) return cut()
      if (skip(e.name, at)) continue
      const p = join(at, e.name), isFolder = e.dir || (e.link && links && host.stat(p)?.dir)
      if (isFolder && enter(p)) { if (left) yield* go(p, left - 1, on); else cut() } else if ((!e.dir) && wanted(e.name, e.link && isFolder)) { files++; yield p }
    }
  }
  if (enter(top)) yield* go(top, depth, new Set())
}

/** The paths a glob stands for: `*`, `?`, `[ab]`, `{a,b}` and `**`. A name that begins with a dot is matched only by a dot. No star stands for what is in the home folder or above it, and a folder is listed only where `enter` lets it. */
export function glob(pattern, enter = () => true) {
  const choice = /\{([^{}]*)\}/.exec(pattern)
  if (choice) return [...new Set(choice[1].split(',').flatMap(c => glob(pattern.slice(0, choice.index) + c + pattern.slice(choice.index + choice[0].length), enter)))]
  const like = part => new RegExp('^' + (/^[*?[]/.test(part) ? '(?!\\.)' : '') + part.replace(/[.+^$()|\\]/g, '\\$&').replace(/\*/g, '[^/]*').replace(/\?/g, '[^/]').replace(/\[!/g, '[^') + '$', 'i')
  const list = at => enter(at) ? entries(at) ?? [] : []
  const go = (at, parts) => {
    if (!parts.length) return host.stat(at || '/') ? [at || '/'] : []
    const [part, ...rest] = parts, here = at || '/'
    if (part === '**') {
      const under = [here]; for (const d of under) if (under.length < 5000 && !isWide(d)) for (const e of list(d)) if (e.dir && !e.name.startsWith('.') && e.name !== 'node_modules') under.push(join(d, e.name))
      return isWide(here) ? [] : under.flatMap(d => go(d, rest))
    }
    if (!/[*?[]/.test(part)) return go(`${at}/${part}`, rest)
    if (isWide(here)) return []
    const re = like(part); return list(here).filter(e => re.test(e.name) && (!rest.length || e.dir || e.link)).flatMap(e => go(`${at}/${e.name}`, rest))
  }
  return [...new Set(go('', resolve(pattern).split('/').filter(Boolean)))]
}
