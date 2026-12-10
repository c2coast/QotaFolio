// The mod learns its session's limits from Claude Code and puts them in each post as `session.limits`.
// recordings/room/limits/ holds one stand-in session, `tools/standin six --limits 1797156000`, run on Claude Code
// 2.1.334 with the plugin's mod: events.jsonl is what the mod took, as the three-levels recording holds it, and
// each `measure` line is the list of limits that Claude Code gave it, at the session's start or at
// session.measure. posts.jsonl is what the mod posted, with the cut of the events that each post stands after.
// The replay gives each post's agents and limits back. Its session's id and folder are made up, as the
// repository is public. When the mod's posts change on purpose, record the session again and write the cuts.
// Every other expected value is worked out by hand from the stand-in's script (tools/standin-model.py).
import assert from "node:assert/strict";
import { readFileSync, writeFileSync } from "node:fs";
import { test } from "node:test";
import { Room } from "../plugin/mod/room.ts";
import { noteLimits } from "../plugin/mod/hub.ts";

const lines = (name) => readFileSync(new URL(`../recordings/room/limits/${name}.jsonl`, import.meta.url), "utf8").trim().split("\n").map((l) => JSON.parse(l));
const events = lines("events");
const postsUrl = new URL("../recordings/room/limits/posts.jsonl", import.meta.url);
const posts = lines("posts");

/** The Room and the limits as the mod held them when it made post `n` of `cuts`. A stub hub that is off
 * posts nothing, so `noteLimits` only keeps what the mod keeps. */
function postAt(cuts, n) {
  const room = new Room(posts[0].body.agents[0].startedAt);
  const hub = { room, limits: null, limitsNew: false, off: true };
  let taken = 0;
  let agents;
  for (let i = 0; i <= n; i++) {
    for (; taken < cuts[i].events; taken++) {
      const e = events[taken];
      if (e.ev === "measure") noteLimits(null, hub, e.rateLimits);
      else room.take(e);
    }
    ({ statements: agents } = room.statements(posts[i].at));
  }
  return { agents: JSON.parse(JSON.stringify(agents)), limits: hub.limits ?? undefined };
}

if (process.env.QF_RECORD_CUTS) {
  const cuts = [];
  for (let n = 0; n < posts.length; n++) {
    for (let upto = cuts.at(-1)?.events ?? 0; upto <= events.length && !cuts[n]; upto++) {
      cuts[n] = { events: upto };
      try {
        const got = postAt(cuts, n);
        assert.deepEqual(got.agents, posts[n].body.agents);
        assert.deepEqual(got.limits, posts[n].body.session.limits);
      } catch {
        cuts[n] = undefined;
      }
    }
    assert.ok(cuts[n], `no cut of the events gives post ${n + 1}`);
  }
  writeFileSync(postsUrl, posts.map((p, n) => JSON.stringify({ ...p, cut: cuts[n] })).join("\n") + "\n");
}

test("replaying the events through the mod gives each recorded post, its agents and its limits", () => {
  const cuts = posts.map((p) => p.cut);
  assert.ok(cuts.every((c) => Number.isInteger(c?.events)), "posts.jsonl has no cut: see the head of this file");
  for (let n = 0; n < posts.length; n++) {
    const got = postAt(cuts, n);
    assert.deepEqual(got.agents, posts[n].body.agents, `post ${n + 1}`);
    assert.deepEqual(got.limits, posts[n].body.session.limits, `post ${n + 1}'s limits`);
  }
});

// The script gives every answer one window, the week, 21 % used, that resets at epoch 1797156000, which is
// 2026-12-13 at 10:00 UTC. Claude Code reads the first answer's headers after the first step, so the first
// post, made before it, has no field, and every post after it has the week, with no percent.
const WEEK = [{ kind: "seven_day", resetsAt: "2026-12-13T10:00:00.000Z" }];

test("the posts carry the week from the first answer on, and until then no field", () => {
  assert.equal(posts.length, 3);
  assert.deepEqual(posts.map((p) => p.body.session.limits), [undefined, WEEK, WEEK]);
  assert.ok(!("limits" in posts[0].body.session), "until the headers are read, the field is absent");
});

test("the list Claude Code gave at the session's start was empty, and the mod kept the week that came after it", () => {
  const measures = events.filter((e) => e.ev === "measure");
  assert.deepEqual(measures[0].rateLimits, [], "the start's list holds nothing: no answer had come");
  for (const m of measures.slice(1)) assert.deepEqual(m.rateLimits, [{ ...WEEK[0], percentUsed: 21 }]);
  assert.equal(new Date(1797156000 * 1000).toISOString(), WEEK[0].resetsAt);
});
