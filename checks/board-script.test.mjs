// The board as one script, which `qota` runs, is the same board that Node runs here. The script is given nothing but the
// language and a host, as in the app, so a module that asks for a name of Node or of the web fails here.
import assert from "node:assert/strict";
import { test } from "node:test";
import vm from "node:vm";
import { boardScript, HOST } from "../tools/gen-board.mjs";
import { board } from "../board/board.mjs";
import { host } from "../board/host.mjs";
import { scratch } from "./scratch.mjs";
import { read } from "./tree.mjs";

const { text, names } = boardScript();
const make = vm.runInNewContext(text);

test("each module of the script gives the names that Node's gives", async () => {
  for (const name of names) {
    const nodes = await import(`../board/${name}`);
    assert.deepEqual(Object.keys(make(host, name)).sort(), Object.keys(nodes).sort(), name);
  }
  assert.ok(names.length > 15 && !names.includes(HOST));
});

test("the script prints what Node prints, for every call of the example", async () => {
  const folder = new URL("../board/example/", import.meta.url).pathname;
  const here = { ...host, cwd: folder };
  const [was, temp] = [host.cwd, host.temp];
  host.cwd = folder;
  try {
    for (const [verb, file] of [["read", "read"], ["draw", "draw"], ["draw", "better"], ["workflow", "workflow"], ["say", "say"]]) {
      const call = read(`board/example/${file}.json`);
      host.temp = here.temp = scratch("board");
      // Each engine begins with the calls before this one, so neither reads what the other kept.
      const until = { draw: ["read"], better: ["read", "draw"], say: ["read", "draw", "better"] }[file] ?? [];
      for (const each of until) await board([each === "better" ? "draw" : each], read(`board/example/${each}.json`));
      const kept = host.temp;
      const nodes = await board([verb], call);
      host.temp = here.temp = scratch("board");
      assert.notEqual(host.temp, kept);
      const ours = make(here, "board.mjs").board;
      for (const each of until) await ours([each === "better" ? "draw" : each], read(`board/example/${each}.json`));
      assert.equal(await ours([verb], call), nodes, file);
    }
  } finally {
    host.cwd = was;
    host.temp = temp;
  }
});
