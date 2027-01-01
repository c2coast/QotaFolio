// Counts Claude's tokens in a text, with no network.
// The vocabulary is a measured reconstruction of Claude's tokenizer (vendor/claude-tokens), and the count is the
// cheapest way to lay its pieces over the text. Ported from can1357/oh-my-pi, which ported it from sanderland/ctok.
// Left out: the tables for scripts nobody here writes (Thai, Indic and Syriac marks), which count a little high.
// `tokens(text)` is the count of the text alone, as content inside a message.
import { host } from './host.mjs'

/** What one character counts where no text is counted: of a text as it stands, and of a file as a tool shows it, with its line numbers. The middle of the 708 files of this repository that hold 2,000 to 100,000 characters, counted here on 1 January 2027. Eight in ten lie within a tenth of it. */
export const PER_CHAR = 0.38
export const PER_CHAR_OPENED = 0.42

const BOW = 1, EOW = 2, SHIFT = 4              // the vocabulary's own marks: word begins, word ends, capital first
const PUNCT = new Set('—»«•°„–−£§€…√→（№†└│།·─═█')
const SUFFIX = new Set(['s', 't', 'd', 'm', 'll', 're', 've'])
/** A text's bytes. The engine in macOS has the language alone, and so no TextEncoder. */
const utf8 = text => [...text.toWellFormed()].flatMap(c => { const o = c.codePointAt(0); return o < 0x80 ? [o] : o < 0x800 ? [0xc0 | o >> 6, 0x80 | o & 63] : o < 0x10000 ? [0xe0 | o >> 12, 0x80 | o >> 6 & 63, 0x80 | o & 63] : [0xf0 | o >> 18, 0x80 | o >> 12 & 63, 0x80 | o >> 6 & 63, 0x80 | o & 63] })

let next, ends                                  // the vocabulary as a tree: next.get(node * 256 + byte), ends[node]
let byteRuns                                    // pieces of a character's bytes, for a character no piece covers

/** Reads the vocabulary, before the first count. */
function load(blob) {
  let at = 8
  const u16 = () => blob[at++] | blob[at++] << 8
  const varint = () => { let v = 0, s = 0, b; do { b = blob[at++]; v |= (b & 127) << s; s += 7 } while (b & 128); return v }
  next = new Map(); ends = [false]; byteRuns = new Set()
  let runs = u16(); const pieces = u16() + u16() * 65536
  while (runs--) { const n = blob[at++]; byteRuns.add(blob.subarray(at, at += n).join()) }
  const path = [0]
  for (let i = 0; i < pieces; i++) {
    path.length = varint() + 1                  // pieces come sorted, each sharing a beginning with the one before
    for (let n = varint(); n--;) {
      const key = path.at(-1) * 256 + blob[at++], node = ends.length
      next.set(key, node); ends.push(false); path.push(node)
    }
    ends[path.at(-1)] = true
  }
}

const kind = c => {
  const o = c.codePointAt(0)
  if (o < 128) return (o | 32) >= 97 && (o | 32) <= 122 ? 'word' : o >= 48 && o <= 57 ? 'digit' : o === 32 || (o >= 9 && o <= 13) ? 'space' : 'punct'
  if (PUNCT.has(c)) return 'punct'
  if (o >= 0x10000 || (o >= 0x3400 && o <= 0x9fff) || (o >= 0xac00 && o <= 0xd7a3)) return 'hard'
  if (/\p{Z}/u.test(c)) return 'space'
  if (/[\p{L}\p{M}]/u.test(c)) return 'word'
  return /[\p{P}\p{S}\p{Cf}]/u.test(c) && !(o > 0x3000 && o < 0x3040) ? 'sign' : 'hard'
}

/** The text as the vocabulary spells it: words lowered and wrapped in marks, one space between two words swallowed. */
function marked(text) {
  const s = text.replace(/[\t-\r ]+$/, '').normalize('NFC').replace(/\0/g, ' ')
    .replace(/[\x01-\x08\x0b-\x1f\x7f-\x9f\ue000-\uf8ff]/g, '').replace(/[\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f]/g, ' ')
  const runs = []
  for (const m of s.matchAll(/[A-Za-z]+|[0-9]+|[ \t\n]+|[!-\/:-@\[-`{-~]+|[^\x00-\x7f]/g)) {
    const k = kind(m[0]), last = runs.at(-1)
    if (last && last.k === k) last.s += m[0]; else runs.push({ k, s: m[0] })
  }
  const out = []
  let guard = 0
  const push = str => { for (let i = 0; i < str.length; i++) { const o = str.charCodeAt(i); if (o < 128) out.push(o); else { for (const b of utf8(str.slice(i))) out.push(b); return } } }
  const begin = () => {
    const mark = out.at(-1) === SHIFT, at = out.length - (mark ? 1 : 0)
    let seam = at >= 3 && out[at - 1] === 32 && out[at - 2] === EOW
    if (seam) { let b = at - 3; while ((out[b] & 0xc0) === 0x80) b--; seam = b >= guard }
    if (seam) { out.pop(); if (mark) { out.pop(); out.push(SHIFT) } }   // and not by its length: the engine of macOS counts the whole array for that
    out.push(BOW)
    if (seam) guard = out.length
  }
  runs.forEach((r, i) => {
    const before = runs[i - 1], after = runs[i + 1]
    if (r.k === 'word') {
      const first = [...r.s][0], rest = r.s.slice(first.length)
      const capital = first !== first.toLowerCase() && rest === rest.toLowerCase()
      const contraction = before?.s === "'" && SUFFIX.has(r.s) && !['punct', 'sign'].includes(runs[i - 2]?.k)
      if (capital) out.push(SHIFT)
      if (!contraction) begin()
      push(capital ? r.s.toLowerCase() : r.s); out.push(EOW)
    } else if (r.k === 'punct' || r.k === 'sign') {
      const opens = r.s === "'" && after?.k === 'word'
      if (before?.k === 'space' && before.s.endsWith(' ') && !opens) begin()
      push(r.s)
      if (after?.k === 'space' && after.s[0] === ' ' && after.s[1] !== ' ') out.push(EOW)
    } else push(r.s)
  })
  return out
}

/** What a character costs that no piece covers: its bytes, in the fewest runs. */
function byBytes(bytes) {
  const best = [0]
  for (let i = 1; i <= bytes.length; i++) {
    best[i] = best[i - 1] + 1
    for (let j = 0; j < i - 1; j++) if (byteRuns.has(bytes.slice(j, i).join())) best[i] = Math.min(best[i], best[j] + 1)
  }
  return best[bytes.length]
}

export function tokens(text) {
  if (!next) load(host.ownBytes('vendor/claude-tokens/vocab-4.7.bin'))
  const b = marked(text), n = b.length, best = new Uint32Array(n + 1).fill(0xffffffff)
  best[0] = 0
  for (let i = 0; i < n; i++) {
    const cost = best[i]
    if (cost === 0xffffffff) continue           // inside a character
    const size = b[i] < 0xc0 ? 1 : b[i] < 0xe0 ? 2 : b[i] < 0xf0 ? 3 : 4
    let node = 0, whole = false
    for (let j = i; j < n; j++) {
      node = next.get(node * 256 + b[j])
      if (node === undefined) break
      if (ends[node]) { if (j + 1 - i === size) whole = true; if (cost + 1 < best[j + 1]) best[j + 1] = cost + 1 }
    }
    if (!whole) { const c = cost + byBytes(b.slice(i, i + size)); if (c < best[i + size]) best[i + size] = c }
  }
  return best[n]
}
