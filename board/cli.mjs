// The board on Node, for the tests and for whoever works on it: `node board/cli.mjs <verb> < call.json` prints what
// `qota board <verb> < call.json` prints. Here a stranger's script plays in this same process, so play only your own.
import { readFileSync } from 'node:fs'
import { board } from './board.mjs'

board(process.argv.slice(2), process.stdin.isTTY ? '' : readFileSync(0, 'utf8')).then(text => console.log(text), e => { console.error(e.message); process.exitCode = 1 })
