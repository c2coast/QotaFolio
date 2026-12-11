// What the tests of the Room's recordings share: reading a recording of recordings/room/<name>/, and the mod's Room as it
// was when it made each post. A recording is events.jsonl, what the mod took, and posts.jsonl, what it posted: each line
// `{"at": <ms>, "pid": <the poster>, "want": <the agents whose lines it carries>, "body": <the post>, "answer": <the app's
// answer, or null>}`. The head of tools/standin says how a recording is made, and tools/standin-record.py what is done
// to it.
//
// The mod reads Claude Code's list just before each post and takes it as a `roster` event, then makes the post from the
// Room at once. So the nth roster of events.jsonl is the moment of the nth post, and the post carries the lines of the
// agents in its `want`: those the answer to the post before it wanted, unless that answer did not come in time.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { Room } from "../plugin/mod/room.ts";

const lines = (url) => readFileSync(url, "utf8").trim().split("\n").map((l) => JSON.parse(l));

export function load(name) {
  const folder = new URL(`../recordings/room/${name}/`, import.meta.url);
  return { name, events: lines(new URL("events.jsonl", folder)), posts: lines(new URL("posts.jsonl", folder)) };
}

const wire = (agents) => JSON.parse(JSON.stringify(agents));

/** Asserts that the replay gives each recorded post, body for body: the Room made from the events up to each roster. */
export function holdsPosts({ name, events, posts }) {
  const rosters = events.flatMap((e, i) => (e.ev === "roster" ? [i] : []));
  assert.equal(rosters.length, posts.length, `${name}: ${rosters.length} rosters in events.jsonl and ${posts.length} posts`);
  const room = new Room(posts[0].body.agents[0].startedAt);
  let taken = 0;
  for (let n = 0; n < posts.length; n++) {
    while (taken <= rosters[n]) room.take(events[taken++]);
    assert.deepEqual(wire(room.statements(new Set(posts[n].want))), posts[n].body.agents, `${name}: post ${n + 1}`);
  }
}

const ALL = { has: () => true };

/** Replays events into a Room. The view holds every agent a list has named, as the Room last said it, with all its
 * lines: one that a list no longer names keeps its last row, as the app keeps an agent that ended. `at` sees the view
 * after each event. */
export function replay(stream, at = () => {}) {
  const room = new Room(stream[0].t);
  const view = new Map();
  for (const e of stream) {
    room.take(e);
    for (const s of room.statements(ALL)) view.set(s.id, s);
    at(e, view);
  }
  return { room, view };
}
