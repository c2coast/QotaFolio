// The mod learns its session's limits from Claude Code and puts them in each post as `session.limits`.
// recordings/room/limits/ holds one stand-in session, `tools/standin six --limits 1797156000`, on Claude Code 2.1.341
// with the plugin's mod: events.jsonl is what the mod took, as the three-levels recording holds it, and each `measure`
// line is the list of limits that Claude Code gave it, at the session's start or at session.measure. posts.jsonl is
// what the mod posted, each post made at its roster, as checks/room-replay.mjs says. The replay gives each post's rows
// and limits back. Its session's id and folder are made up, as the repository is public. When the mod's posts change
// on purpose, make the recording again, as the head of tools/standin says.
// Every other expected value is worked out by hand from the stand-in's script (tools/standin-model.py).
import assert from "node:assert/strict";
import { test } from "node:test";
import { Room } from "../plugin/mod/room.ts";
import { noteLimits } from "../plugin/mod/hub.ts";
import { load } from "./room-replay.mjs";

const { events, posts } = load("limits");

test("replaying the events through the mod gives each recorded post, its rows and its limits", () => {
  const room = new Room(posts[0].body.agents[0].startedAt);
  // A stub hub that is off posts nothing, so `noteLimits` only keeps what the mod keeps.
  const hub = { room, limits: null, changed: false, off: true };
  let n = 0;
  for (const e of events) {
    if (e.ev === "measure") noteLimits(null, hub, e.rateLimits);
    else room.take(e);
    if (e.ev !== "roster") continue;
    assert.deepEqual(JSON.parse(JSON.stringify(room.statements(new Set(posts[n].want)))), posts[n].body.agents, `post ${n + 1}`);
    assert.deepEqual(hub.limits ?? undefined, posts[n].body.session.limits, `post ${n + 1}'s limits`);
    n++;
  }
  assert.equal(n, posts.length);
});

// The script gives every answer one window, the week, 21 % used, that resets at epoch 1797156000, which is
// 2026-12-13 at 10:00 UTC. The list Claude Code gives at the session's start is empty, because no answer has come.
const WEEK = [{ kind: "seven_day", resetsAt: "2026-12-13T10:00:00.000Z" }];

test("a post made after Claude Code read the first answer's headers carries the week, and one made before carries no field", () => {
  const week = events.findIndex((e) => e.ev === "measure" && e.rateLimits.length > 0);
  const rosters = events.flatMap((e, i) => (e.ev === "roster" ? [i] : []));
  assert.equal(new Date(1797156000 * 1000).toISOString(), WEEK[0].resetsAt);
  assert.ok(week > 0, `the week came at event ${week + 1}`);
  posts.forEach((p, n) => {
    if (rosters[n] > week) assert.deepEqual(p.body.session.limits, WEEK, `post ${n + 1}`);
    else assert.ok(!("limits" in p.body.session), `post ${n + 1}, before the headers were read, has no field`);
  });
});

test("the list Claude Code gave at the session's start was empty, and each list after it holds the week", () => {
  const measures = events.filter((e) => e.ev === "measure");
  assert.deepEqual(measures[0].rateLimits, [], "the start's list holds nothing: no answer had come");
  for (const m of measures.slice(1)) assert.deepEqual(m.rateLimits, [{ ...WEEK[0], percentUsed: 21 }]);
});
