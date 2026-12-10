// What the tests of the Room's recordings share: reading a recording of recordings/room/<name>/, and the mod's Room as it was
// when it made each post. A recording is events.jsonl, what Claude Code handed the mod, and posts.jsonl, what the mod posted,
// each post with the cut of the events that it was made from. room.test.mjs says how a recording is made.
import assert from "node:assert/strict";
import { readFileSync, writeFileSync } from "node:fs";
import { Room } from "../plugin/mod/room.ts";

const lines = (url) => readFileSync(url, "utf8").trim().split("\n").map((l) => JSON.parse(l));

export function load(name) {
  const postsUrl = new URL(`../recordings/room/${name}/posts.jsonl`, import.meta.url);
  return { name, events: lines(new URL(`../recordings/room/${name}/events.jsonl`, import.meta.url)), posts: lines(postsUrl), postsUrl };
}

/** The Room as the mod had it when it made post `n` of `cuts`: it was born when the main loop started, took the events up to
 * the cut, and had the post before it failed first, which marks its agents changed again. */
export function postAt({ events, posts }, cuts, n) {
  const room = new Room(posts[0].body.agents[0].startedAt);
  let taken = 0;
  let failed = null;
  let agents;
  for (let i = 0; i <= n; i++) {
    while (taken < cuts[i].events) room.take(events[taken++]);
    if (cuts[i].retried) failed?.();
    ({ statements: agents, failed } = room.statements(posts[i].at));
  }
  return agents;
}

const wire = (agents) => JSON.parse(JSON.stringify(agents));

/** Finds a cut for each post, and writes the cuts into posts.jsonl. A post's body can stay the same over several events, such as
 * the second round of an agent's window, which changes nothing a post shows but marks the agent changed. So a cut that gives
 * a post's body is kept only if the posts after it still have theirs: the search goes back to the next cut of the run if not. */
export function recordCuts(rec) {
  const { events, posts, postsUrl } = rec;
  const cuts = [];
  const matches = (n) => {
    try {
      assert.deepEqual(wire(postAt(rec, cuts, n)), posts[n].body.agents);
      return true;
    } catch {
      return false;
    }
  };
  const search = (n, from) => {
    if (n === posts.length) return true;
    let ran = false;
    for (let upto = from; upto <= events.length; upto++) {
      let now = false;
      for (const retried of [false, true]) {
        cuts[n] = { events: upto, retried };
        if (!matches(n)) continue;
        now = true;
        if (search(n + 1, upto)) return true;
      }
      // A body that matched, and stopped matching, is past its run of cuts.
      if (ran && !now) break;
      ran ||= now;
    }
    return false;
  };
  assert.ok(search(0, 0), `no cuts of the events give the posts of ${rec.name}`);
  writeFileSync(postsUrl, posts.map((p, n) => JSON.stringify({ ...p, cut: cuts[n] })).join("\n") + "\n");
}

/** Asserts that the replay gives each recorded post, body for body. */
export function holdsPosts(rec) {
  const cuts = rec.posts.map((p) => p.cut);
  assert.ok(cuts.every((c) => Number.isInteger(c?.events)), `${rec.name}: posts.jsonl has no cut: see the head of room.test.mjs`);
  for (let n = 0; n < rec.posts.length; n++) assert.deepEqual(wire(postAt(rec, cuts, n)), rec.posts[n].body.agents, `${rec.name}: post ${n + 1}`);
}

/** Replays events into a Room, as the app would hear them: each post's statements merged into what it holds, a statement
 * without lines keeping the lines it had. `at` sees the view after each event. */
export function replay(stream, at = () => {}) {
  const room = new Room(stream[0].t);
  const view = new Map();
  for (const e of stream) {
    room.take(e);
    for (const s of room.statements(e.t).statements) view.set(s.id, { ...s, lines: s.lines ?? view.get(s.id)?.lines });
    at(e, view);
  }
  return { room, view };
}
