// Reads a page of text into blocks, and the blocks into items. It knows Markdown and plain prose, and nothing of any subject.
// A block is a heading, a list item, a table row, a paragraph or a line of code, with its lines joined, because a sentence
// wraps over lines and a path in its second line still belongs to the verb in its first.

export const VERB = /^(?:then |now |first,? |next,? |finally,? |please |also |and )?(?:add|allow|apply|ask|audit|bring|build|change|check|choose|clean|close|collect|commit|compare|compile|continue|convert|copy|count|create|cut|decide|define|delete|deploy|describe|design|do|document|draft|draw|ensure|extend|extract|fetch|file|fill|find|finish|fix|follow|generate|give|go|hand|have|implement|import|improve|install|keep|land|launch|leave|let|link|list|load|look|lower|make|mark|measure|merge|migrate|mine|move|name|open|order|pick|plan|port|post|prepare|print|produce|propose|prove|publish|put|raise|read|rebase|record|reduce|remove|rename|replace|report|reproduce|rerun|research|review|rewrite|run|save|say|scan|search|send|set|settle|ship|show|sort|specify|split|start|state|stop|store|survey|sweep|switch|take|tell|test|translate|try|turn|update|upgrade|use|validate|verify|wire|wrap|write)\b/i
export const MUST = /\b(?:must|shall|has to|have to|needs? to|is to|are to|should)\b/i
export const NEVER = /^\W*(?:never|do not|don['’]t|(?:no|nothing|nobody|none|neither)\b(?![^.]{0,60}\b(?:was|were|had|did)\b))|\b(?:must|may|shall|should|can) not\b|\b(?:and|is|are|but|must|[.:;,]) never\b|\bnever (?:an?|the|in|on|by|to|from|your|his|any)\b/i
const DONE = /^\W*(?:(?:done|landed|merged|finished|completed?|shipped|closed)\b(?!\W*(?:when|if|once|only|means|is|criteria)\b)(?!\s+(?:the|an?|all|each|every)\b)|✅|✔)|[(—–-]\s*(?:done|landed|merged|shipped)\W*$|^~~.*~~$|^✅|^✔/i

// the columns of a table that lays out work; a row of any other table is a fact, and is marked `data`
const WORKROW = /\b(?:tickets?|tasks?|steps?|phases?|pieces?|jobs?|deliverables?|features?|requirements?|status|owner|builder|waits|depends|blocked|priority|effort|estimate|adds|build|change)\b/i

const READING = '(?:read|re-read|open(?= (?:the|a|an|its|each|both|every|all)\\b| [`"“~/.\\[])|follow|work through|start (?:with|from))\\b(?!-)', NOT = /\b(?:not|never|nobody|no one|none|nor|neither|without|cannot|stop|avoid|skip|instead of|rather than|leave)\b|n['’]t\b/i
const ORDER = new RegExp(`(?:^\\W*(?:(?:please|first|then|next|now|also|always|(?:before|for|to|after|when|if) [^,\`]{1,80},)\\W+)*|(?:[,;:(]|\\band|\\bthen)\\s+(?:then |first |also )?)${READING}`, 'gi'), HEAD = new RegExp(`^\\W*(?:\\d+[.)]\\s*)?(?:first\\W+)?(?:${READING}|start here\\b)`, 'i')
/**
 * Whether a sentence orders its reader to read what it names there. A page outside the work's folder is opened on nothing less, so a
 * sentence that only holds the word does not count, nor one that says not to, nor a name that comes in another part of the sentence.
 */
export function sendsTo(sentence, name) {
  const at = sentence.indexOf(name), before = sentence.slice(0, at); if (at < 0 || NOT.test(before.replace(/`[^`]*`/g, '``'))) return false
  const last = [...before.replace(/`[^`]*`/g, m => '`' + 'x'.repeat(m.length - 2) + '`').matchAll(ORDER)].at(-1); if (!last) return false
  const between = before.slice(last.index + last[0].length).replace(/`[^`]*`?|\[[^\]]*\]\([^)]*\)?|["“][^"”]*["”]/g, '')
  return between.length <= 80 && !/[;:.?!]\s|\b(?:which|that|who|whose|because|since|as|is|are|was|were|has|have|had|it|he|she|they|if|unless|write|edit|change|make|build|delete|move|copy|compare)\b/i.test(between)
}
/** Whether a heading orders the reading of what stands under it. */
export const headSends = head => HEAD.test(head) && !NOT.test(head)
export const saysNot = sentence => NOT.test(sentence)
export const plain = s => s.replace(/\s+/g, ' ').trim()
export const sentences = text => {
  const out = []
  let from = 0
  for (const m of text.matchAll(/[.!?:]["”’)*`]*\s+(?=\S)/g)) {
    const end = m.index + m[0].length, piece = text.slice(from, end)
    if (/\b(?:e\.g|i\.e|etc|vs|cf|No|St|Mr|Ms|Dr)\.\s+$/.test(piece) || /^\s*\d+\.\s+$/.test(piece) || m[0][0] === ':') continue
    out.push({ at: from, text: piece }); from = end
  }
  if (text.slice(from).trim()) out.push({ at: from, text: text.slice(from) })
  return out
}

/** The blocks of a text. `under` is the headings above a block, outermost first. */
export function blocks(text) {
  const out = [], heads = []
  const lines = text.split('\n')
  let open = null, fence = null, start = 0
  if (lines[0] === '---') { const end = lines.indexOf('---', 1); if (end > 0 && end < 60) start = end + 1 }   // a page's own front matter
  const close = () => { open = null }
  const begin = (i, form, t, extra) => { open = { line: i + 1, form, text: t, under: heads.map(h => h.text), ...extra }; out.push(open) }
  for (let i = start; i < lines.length; i++) {
    const l = lines[i], fenced = l.match(/^\s*(```+|~~~+)/)
    if (fenced) { fence = fence ? null : fenced[1]; close(); continue }
    if (fence) { if (l.trim()) begin(i, 'code', l); close(); continue }
    let m
    if (!l.trim() || /^\s*([-*_])(\s*\1){2,}\s*$/.test(l)) close()
    else if (m = l.match(/^(#{1,6})\s+(.+?)\s*#*$/)) {
      close(); while (heads.length && heads.at(-1).level >= m[1].length) heads.pop()
      begin(i, 'heading', m[2], { level: m[1].length }); heads.push({ level: m[1].length, text: `${m[1]} ${m[2]}` }); close()
    } else if (m = l.match(/^(\s*)(?:[-*+•]|(\d+)[.)])\s+(?:\[([ xX])\]\s+)?(.*)$/)) {
      begin(i, m[3] !== undefined ? 'checkbox' : m[2] ? 'number' : 'bullet', m[4], { indent: m[1].length, n: m[2] ? +m[2] : undefined, done: /x/i.test(m[3] ?? '') })
    } else if (/^\s*\|.*\|\s*$/.test(l)) {
      const cells = l.trim().slice(1, -1).split(/(?<!\\)\|/).map(c => c.trim())
      if (cells.every(c => /^:?-+:?$/.test(c))) { const h = out.at(-1); if (h?.form === 'row') h.form = 'columns'; close(); continue }
      const up = out.at(-1), columns = up?.form === 'columns' ? up.cells : up?.form === 'row' ? up.columns : null
      close(); begin(i, 'row', cells.join(' | '), { cells, columns }); close()
    } else if (open) open.text += '\n' + l.replace(/^\s*>\s?/, '')
    else begin(i, 'text', l.replace(/^\s*>\s?/, ''), /^\s*>/.test(l) ? { quoted: true } : {})
  }
  return out
}

export const lineAt = (b, offset) => b.line + (b.text.slice(0, offset).match(/\n/g)?.length ?? 0)

/** What a page lists or orders. `rule` marks what is forbidden: no job makes it, and every job keeps it. */
export function items(bs, allDone) {
  const out = []
  const add = (b, line, text, form, done) => { const t = plain(text); out.push({ line, text: t.length > 1200 ? t.slice(0, 1199) + '…' : t, under: b.under, form, done: Boolean(done || allDone), ...(NEVER.test(t) && !/^(?:read|write|build|make|run)\b/i.test(t) ? { rule: true } : {}) }) }
  for (const b of bs) {
    const past = b.under.some(h => DONE.test(h.replace(/^#+ /, '')))
    if (b.form === 'heading') add(b, b.line, b.text, 'heading', DONE.test(b.text) || past)
    else if (['bullet', 'number', 'checkbox'].includes(b.form)) add(b, b.line, b.text, b.form, b.done || DONE.test(b.text) || past)
    else if (b.form === 'row') { add(b, b.line, b.text, 'row', b.cells.some(c => DONE.test(c)) || past); if (!WORKROW.test((b.columns ?? []).join(' '))) out.at(-1).data = true }
    else if (b.form === 'text') for (const s of sentences(b.text)) {
      const t = plain(s.text).replace(/^[*_"“]+/, '')
      if (t.length > 12 && !/\?$/.test(t) && (VERB.test(t) || MUST.test(t) || NEVER.test(t))) add(b, lineAt(b, s.at), s.text, 'sentence', past)
    }
  }
  return out
}

/** The first sentence under each heading, where it is no item itself: what the heading is about. */
export const openings = bs => bs.flatMap((b, i) => {
  if (b.form !== 'text' || (i && bs[i - 1].form !== 'heading')) return []
  const s = plain(sentences(b.text)[0]?.text ?? '')
  return s.length > 20 && !items([{ ...b, text: s }]).length ? [{ line: b.line, text: s }] : []
})

/** The labelled lines at a ticket's head, such as **Status:** ready. */
export const fields = bs => Object.fromEntries(bs.filter(b => b.form === 'text' || b.form === 'bullet').flatMap(b => {
  const m = b.text.match(/^\*\*([A-Z][\w ]{2,24}?):?\*\*:?\s*([\s\S]+)/) ?? b.text.match(/^([A-Z][a-z]{2,12}(?: by)?): ([^\n]+)$/)
  return m ? [[m[1].toLowerCase(), { line: b.line, text: plain(m[2]) }]] : []
}))
