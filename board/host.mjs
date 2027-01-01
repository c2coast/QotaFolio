// The one place where the board touches the Mac. Every other module asks `host` and names nothing of Node, so the same
// modules run on Node, for the tests, and inside `qota`, which puts its own functions of the same names in the place of this
// file (app/board/BoardHost.swift). Each function answers at once. What is not there, or may not be read, is null and never an
// error, but for `stat`, which says when macOS refuses.
import fs from 'node:fs'
import os from 'node:os'
import { execFileSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'

const quietly = f => { try { return f() } catch { return null } }
const beside = name => fileURLToPath(new URL(name, import.meta.url))

export const host = {
  home: os.homedir(), cwd: process.cwd(), temp: os.tmpdir(), cores: os.availableParallelism(),
  /** What a path leads to: { dir, size, real }, where `real` is the path with every link followed. A device or a pipe is null, because to read one would never end. { refused: true } when macOS does not let it be asked. */
  stat: path => { try { const s = fs.statSync(path); return !s.isDirectory() && !s.isFile() ? null : { dir: s.isDirectory(), size: s.size, real: fs.realpathSync.native(path) } } catch (e) { return ['EPERM', 'EACCES'].includes(e.code) ? { refused: true } : null } },
  /** A folder's entries in the order of their names, each with its kind before its name: `/` a folder, `@` a link, `.` anything else. */
  list: path => quietly(() => fs.readdirSync(path, { withFileTypes: true }).map(e => (e.isDirectory() ? '/' : e.isSymbolicLink() ? '@' : '.') + e.name)),
  read: path => quietly(() => fs.statSync(path).isFile() ? fs.readFileSync(path, 'utf8') : null),
  /** Writes a file whole, and the folders above it. Says what went wrong, or null. */
  write: (path, text) => { try { fs.mkdirSync(path.replace(/[^/]*$/, ''), { recursive: true, mode: 0o700 }); fs.writeFileSync(path, text); return null } catch (e) { return e.message } },
  /** Removes a folder that the board made, with what is in it. */
  remove: path => { quietly(() => fs.rmSync(path, { recursive: true, force: true })); return null },
  /** What git prints in a folder. Null when it fails, and when this Mac has none. */
  git: (root, args) => { try { return execFileSync('git', ['-C', root, ...args], { encoding: 'utf8', maxBuffer: 1 << 29, stdio: ['ignore', 'pipe', 'ignore'], timeout: 20000, env: { ...process.env, GIT_ALLOW_PROTOCOL: 'none', GIT_NO_LAZY_FETCH: '1', GIT_OPTIONAL_LOCKS: '0' } }) } catch (e) { return e.status === 1 ? e.stdout || '' : null } },
  /** A file the board ships with, as text or as bytes. */
  own: name => quietly(() => fs.readFileSync(beside(name), 'utf8')),
  ownBytes: name => fs.readFileSync(beside(name)),
  /** What this person's own record says, as JSON (SHAPES.md, section 7). Null where no record is at hand, as on Node. */
  record: () => null,
  /** What a launch of agents takes of this person's accounts, for the words of `qota usage`. Null where no record is at hand. */
  takes: () => null,
  /** Plays a stranger's script: the same answer as `play(text, options)`, as JSON, or an error that says in a sentence why there is none. `qota` plays it in a process of its own, in an engine that is given none of these functions. */
  play: async (text, options) => (await import('./play.mjs')).playJSON(text, options),
}
