// The board: what `qota board read | draw | say` and `qota usage --workflow` do. SHAPES.md is the contract of every shape here.
//
//   read       a body of work, into the page an expert reads in place of it
//   draw       a drawing of it, into one page: what it takes, what the instruments see, when it runs, what did better elsewhere
//              and what else would do each kind of job. `--way better` is a second way of the same work, beside the first
//   say        the expert's own page, held against what was printed. It says what is not right yet, or the lines to close with
//   workflow   a workflow's script alone, played: how many agents, what drives their number and what they take
//
// A call is one JSON object. Its words may give any part of it too: `--root <folder>`, and paths. Between the calls of one
// estimate the intake, the drawings and the printed pages lie in a folder of the Mac's temporary folder that is named by the
// seat, the agent who asks, because one session can hand over two works at once. `read` begins it, and `say` removes it when
// nothing is left to put right. No page names it. Each verb loads only the machines it needs.
import { dirname, join, resolve } from './path.mjs'
import { host } from './host.mjs'

const fail = text => { throw new Error(text) }
const SCRIPTS = 4   // how many scripts one reading plays, each in a process that may take 20 seconds

/**
 * What one estimate keeps between its calls, in one file of its own folder:
 *   { intake, read, ways: { first: { drawing, text, price, figure }, better: { … } }, old: [text, …] }
 * `read` and each `text` are pages as they were printed, `price` and `figure` what was priced for them, and `old` holds the pages
 * of drawings that have changed since.
 */
function desk(given) {
  const folder = join(host.temp, 'qota-board', String(given.asker?.seat || 'alone').replace(/[^\w-]/g, '_').slice(0, 80)), file = join(folder, 'estimate.json')
  return {
    load: () => JSON.parse(host.read(file) ?? 'null') ?? { intake: null, read: '', ways: {}, old: [] },
    /** Keeps them, and gives the page with a line more when it cannot, as inside a sandbox that lets a command write in few places. */
    save: (kept, page) => { const wrong = host.write(file, JSON.stringify(kept)); return wrong ? `${page}\n\nThis page could not be kept (${wrong}), so the next call of the board knows nothing of it. Run the board outside the sandbox to have its calls follow on each other.` : page },
    clear: () => host.remove(folder)
  }
}

/** The rates to price with and the accounts to price for: the person's own where his record says them (SHAPES.md, section 7), and where his conversations are compacted when the call says it. */
async function record({ holds } = {}) {
  const own = JSON.parse(host.record() ?? 'null'), base = JSON.parse(host.own('rates-default.json')), { fromRecord } = await import('./rates.mjs')
  return { rates: { ...base, ...(own && { ...fromRecord(own.agents), week: own.week, halfUntil: own.halfUntil }), ...(holds && { holds }) }, account: own?.account ?? null }
}

/** The drawing with its lead filled in by who asks, for what the drawing leaves out. */
const led = (d, { model, effort, context } = {}) => ({ ...d, lead: { ...(model && { model: /fable|opus|sonnet|haiku/i.exec(model)?.[0].toLowerCase() ?? model }), ...(effort && { effort }), ...(context && { context }), ...d.lead } })

/** Plays a script, with the child workflows it calls, each looked for beside it under the name it is called by. */
async function played(script, name, folder, disk, given) {
  const children = {}
  for (const m of script.matchAll(/\bworkflow\(\s*(?:\{\s*scriptPath:\s*)?['"`]([^'"`$]+)['"`]/g)) for (const p of [m[1], `${m[1]}.js`, `${m[1]}.workflow.js`]) { const t = children[m[1]] ?? disk.look(resolve(folder, p))?.read(); if (t) children[m[1]] = t }
  return JSON.parse(await host.play(script, JSON.stringify({ args: given.args, children, plays: 500, atOnce: Math.min(16, Math.max(1, host.cores - 2)), name })))
}

const VERBS = {
  async read(given) {
    const at = desk(given), root = resolve(given.root ?? '.'), { take } = await import('./take.mjs')
    at.clear()
    const { intake, page, disk } = take({ paths: given.paths, text: given.text, words: given.words, root }), out = [page.trimEnd()]
    const scripts = intake.sources.filter(s => s.role === 'workflow' && s.level === 'work'), late = scripts.slice(SCRIPTS).map(s => s.id)
    for (const s of scripts.slice(0, SCRIPTS)) {
      let text; try {
        const shape = await played(disk.look(s.path).read(), s.path.split('/').pop(), dirname(s.path), disk, given)
        intake.plays.push({ source: s.id, ...shape }); text = (await import('./play.mjs')).page(shape).replace(/^(#+) /gm, '##$1 ')
      } catch (e) { intake.plays.push({ source: s.id, stops: e.message }); text = `It was not played to an end. ${e.message} How many agents it starts is not known.` }
      out.push('', `## The script ${s.id}, played`, '', text)
    }
    if (late.length) out.push('', `Not played, because one reading plays ${SCRIPTS} scripts: ${late.join(', ')}.`)
    const text = out.join('\n'); return at.save({ ...at.load(), intake, read: text }, text)
  },

  async draw(given) {
    const { faults, look, lost, page: findings } = await import('./look.mjs'), { beside, besidePage, figure, page: priced, price, sizesIn } = await import('./price.mjs')
    const d = given.drawing ?? fail('This call holds no drawing.'), isSecond = given.way === 'better', wrong = faults(d), at = desk(given), kept = at.load()
    if (given.way && !isSecond) fail(`No way is called ${given.way}. The second way of a work is called better.`)
    if (wrong.length) fail(`The drawing does not hold together yet:\n- ${wrong.join('\n- ')}`)
    const { rates, account } = await record(given.asker), sizes = one => sizesIn(resolve(one.root ?? kept.intake?.root ?? given.root ?? '.')), mine = led(d, given.asker), p = price(mine, rates, sizes(mine))
    const when = ['## When it runs', '', account ? (await import('./room.mjs')).room(mine, p, account).says.join('\n') : 'Nothing says what the account of this session has left, so nothing says where it would stop the work.']
    const print = text => {
      const { first, better } = kept.ways   // a new first way makes the better one old too, because that page lays the two side by side
      kept.old.push(...(isSecond ? [better] : [first, better]).filter(Boolean).map(way => way.text))
      kept.ways = { ...(isSecond && { first }), [isSecond ? 'better' : 'first']: { drawing: mine, text, price: p, figure: figure(p, rates) } }; return at.save(kept, text)
    }
    if (!isSecond) {
      const { better, instead, page: ways } = await import('./better.mjs')
      return print([priced(mine, p, rates), '', ...when, '', '# What the instruments see', '', findings(look(mine, kept.intake, p)), '', '# What did better elsewhere', '', ways(better(mine)), '', instead(mine, p)].join('\n'))
    }
    const first = kept.ways.first?.drawing ?? fail('Draw the first way of the work before the better one, because the two are laid side by side.'), q = price(first, rates, sizes(first))
    const gone = lost(first, mine), seen = look(first, kept.intake, q).map(f => f.saw), fresh = look(mine, kept.intake, p).filter(f => !seen.includes(f.saw))
    return print([
      gone.length ? `These two ways do not end the same:\n- ${gone.map(g => g.saw).join('\n- ')}\nPut it back in the second drawing, or say on your page why it is no loss.` : 'Every end of the first way is made in the other, and what was checked still is.',
      '', besidePage(first, q, mine, p, beside(first, mine, rates, sizes(first)), rates), '', ...when, '',
      fresh.length ? `# What the instruments see in this way and not in the first\n\n${fresh.map(f => `- ${f.id} ${f.saw}`).join('\n')}` : 'The instruments see nothing in this way that was not in the first.'
    ].join('\n'))
  },

  async say(given) {
    const said = given.page ?? fail('This call holds no page.'), at = desk(given), kept = at.load(), { first, better } = kept.ways
    if (!first) fail('Nothing is drawn yet, so no instrument has given a figure. Draw the work first.')
    const ways = [first, better].filter(Boolean), wrong = (await import('./say.mjs')).say(said, { read: kept.read, old: kept.old, ways })
    if (wrong.length) return `${wrong.length === 1 ? 'One thing is' : `${wrong.length} things are`} not right yet:\n\n${wrong.join('\n\n')}`
    at.clear()
    return ['Nothing is left to put right. Close the page with these lines, as they stand.', '', ...ways.map(way => `${ways.length > 1 ? `"${way.drawing.name}". ` : ''}${way.figure.join('\n')}`)].join('\n')
  },

  async workflow(given) {
    const [path] = given.paths ?? [], root = path ? dirname(resolve(path)) : resolve(given.root ?? '.'), { openDisk } = await import('./take/disk.mjs'), disk = openDisk({ root })
    if (path) disk.look(resolve(path))?.grant()
    const script = given.script ?? (path ? disk.look(resolve(path))?.read() : null) ?? fail(path ? `${path} cannot be read.` : 'This call holds no script.')
    const { launch, page } = await import('./play.mjs'), shape = await played(script, path?.split('/').pop(), root, disk, given), { words, others } = launch(shape, given.asker)
    const takes = [words.length ? host.takes(words) ?? 'No record of this person\'s work is at hand, so nothing says what the script takes.' : '', others ? `${words.length ? 'Not in this: ' : ''}${others === 1 ? 'one agent runs' : `${others} agents run`} on the session's own model or effort, which this call does not say.` : ''].filter(Boolean)
    return [page(shape), ...(takes.length ? ['', '## What it takes', '', takes.join('\n\n')] : [])].join('\n')
  }
}

/**
 * A call: the object, and over it what the words give: `--name value`, and paths. `--args` names a file, whose JSON is the args.
 * A script may come as it is in place of the object, because Claude hands a workflow over as text before any file of it exists.
 */
function call(verb, words, text) {
  const json = (said, of) => { try { return JSON.parse(said) } catch (e) { fail(`${of}: ${e.message}`) } }
  const given = verb === 'workflow' && /^\s*[^{\s]/.test(text) ? { script: text } : json(text.trim() || '{}', 'The call is not one JSON object')
  const rest = [...words], paths = []; while (rest.length) {
    const word = rest.shift(), value = word.startsWith('--') ? rest.shift() ?? fail(`${word} names nothing.`) : paths.push(word)
    if (word === '--args') given.args = json(host.read(resolve(value)) ?? fail(`${value} cannot be read.`), `${value} is not JSON`); else if (word.startsWith('--')) given[word.slice(2)] = value
  }
  return { ...given, ...(paths.length && { paths }) }
}

/** Runs one call, and gives what it prints. What went wrong is an error whose message its reader can act on. */
export async function board([verb, ...words], text = '') {
  if (!Object.hasOwn(VERBS, verb ?? '')) fail(`${verb ? `The board has no verb "${verb}"` : 'This call names no verb'}. It has ${Object.keys(VERBS).join(', ')}.`)
  return VERBS[verb](call(verb, words, text))
}
