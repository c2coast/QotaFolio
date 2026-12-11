// The Deck's recordings: stand-in sessions made by `tools/standin cast <name> --record recordings/room/<name>`. The head of
// that tool says how, and tools/standin-casts/README.md says what each recording holds. Each holds events.jsonl and
// posts.jsonl, as the three-levels recording does (room.test.mjs), and the mod's Room replays each recorded post body for body.
// Every other expected value is worked out by hand from the cast's script (tools/standin-casts/<name>.py), never read off the mod.
import assert from "node:assert/strict";
import { test } from "node:test";
import { holdsPosts, load, replay } from "./room-replay.mjs";

const NAMES = ["cards-3", "cards-5", "cards-8", "cards-10", "cards-20", "families"];
const recs = Object.fromEntries(NAMES.map((n) => [n, load(n)]));

for (const [name, rec] of Object.entries(recs)) {
  test(`${name}: replaying the events through the mod's Room gives each recorded post, body for body`, () => holdsPosts(rec));
}

/** The agents at the end of a recording, by description, and the whole view. */
function end(name) {
  const { view } = replay(recs[name].events);
  const agents = [...view.values()];
  const named = (d) => agents.filter((a) => a.description === d);
  return { view, agents, named, one: (d) => (assert.equal(named(d).length, 1, d), named(d)[0]), cards: agents.filter((a) => a.parent === "main") };
}
const percent = (a) => Math.round((100 * a.context.tokens) / a.context.window);
const lines = (a, kind) => a.lines.filter((l) => l.kind === kind);

test("cards-3: three cards, a table in an answer, said in one line, a run of reads, a run of one MCP operation, 0, 49 and 79 percent", () => {
  const { agents, cards, one } = end("cards-3");
  assert.equal(agents.length, 4);
  assert.deepEqual(cards.map((a) => a.description), ["Time each step of the export", "Read the exporter code", "Check what the docs say about batching"]);
  assert.deepEqual(cards.map(percent), [49, 0, 79]);
  // The answer's table, as a said line flattens it: the cast's markdown with each new line a space.
  assert.equal(lines(one("Time each step of the export"), "said").at(-1).text,
    "The numbers are in. | Step | Time | |---|---| | load | 4.2 s | | render | 11.8 s | | write | 2.1 s | The render step takes most of the time.");
  // The render step is timed three times in a row with no word between.
  const ran = lines(one("Time each step of the export"), "ran").map((l) => l.text);
  assert.deepEqual(ran, ["Time the load step", "Time the render step", "Time the render step", "Time the render step", "Time the write step"]);
  assert.deepEqual(lines(one("Read the exporter code"), "ran").map((l) => [l.tool, l.text]), [["Read", "src/exporter.py"], ["Read", "src/render.py"], ["Read", "src/config.py"], ["Read", "src/config.py"], ["Read", "src/render.py"]]);
  assert.deepEqual(lines(one("Read the exporter code"), "said").map((l) => l.text).slice(0, 3), Array(3).fill("Let me read the three files."));
  assert.deepEqual(lines(one("Check what the docs say about batching"), "ran").map((l) => l.tool), Array(3).fill("mcp__docs__search"));
});

test("cards-5: a failure with its reason, a stop by hand, an agent with an agent of its own that has no description, one right-to-left line, 50 and 80 percent", () => {
  const { agents, cards, one } = end("cards-5");
  assert.equal(agents.length, 7);
  assert.equal(cards.length, 5);
  const lint = one("Run the style check");
  assert.deepEqual([lint.status, lint.failure, lint.effort], ["failed", "API Error: Request rejected (429) · You have hit your usage limit for this plan.", "high"]);
  assert.deepEqual([one("Watch the staging build").status, one("Watch the staging build").failure], ["stopped", null]);
  const docs = one("Update the install guide");
  // The agent of its own was launched with no description, so its line and its card go by its type.
  const arabic = one("");
  assert.deepEqual([arabic.parent, arabic.type, lines(docs, "launched").map((l) => l.text)], [docs.id, "general-purpose", ["general-purpose"]]);
  assert.equal(lines(arabic, "said").at(-1).text, "لا توجد بيانات لهذا الأسبوع بعد.");
  assert.deepEqual([percent(one("Draft the 2.4 changelog")), percent(one("Run the unit tests"))], [50, 80]);
  // A raw command, a failed exit, the same action again, and the main loop's two identical notices.
  const tests = lines(one("Run the unit tests"), "ran");
  assert.deepEqual(tests.map((l) => l.text), ["Run the unit tests", "Run the unit tests", "Run the unit tests", "cat docs/integration.log"]);
  assert.deepEqual([tests.at(-1).result, tests.at(-1).ok], ["exit 1", false]);
  // Claude Code 2.1.341 tells the main loop of the stop it made, then of each smoke run.
  const notices = lines(agents.find((a) => a.id === "main"), "message").filter((l) => l.from === "task").map((l) => l.text);
  assert.deepEqual(notices, ['Agent "Watch the staging build" was stopped by Claude', ...Array(2).fill('Background command "Run the smoke test" completed (exit code 0)')]);
  // Files read, then one written; a changed file and a new one.
  assert.deepEqual(lines(one("Draft the 2.4 changelog"), "ran").map((l) => [l.tool, l.text]), [["Read", "docs/commits-2.3-2.4.txt"], ["Read", "docs/CHANGELOG-2.3.md"], ["Write", "docs/CHANGELOG-2.4.md"]]);
});

test("cards-8: every model and effort, two names that start alike, a compaction, a text still being written, a URL and a cd", () => {
  const { cards, one, view } = end("cards-8");
  assert.equal(cards.length, 8);
  const dials = Object.fromEntries(cards.map((a) => [a.description, `${a.model.split("-")[1]} ${a.effort}`]));
  assert.deepEqual(dials, {
    "Port the queue client": "sonnet high", "Review the queue client tests": "haiku low", "Review the queue client benchmarks": "haiku low",
    "Summarise the open queue tickets": "opus medium", "Check the message schema": "sonnet medium", "Plan the rollout order": "opus max",
    "Check the canary health": "haiku medium", "Find the owner of each topic": "sonnet low",
  });
  const tickets = one("Summarise the open queue tickets");
  const [compacted] = lines(tickets, "compacted");
  assert.equal(compacted.text, "context compacted");
  assert.ok(compacted.before >= 1_000_000 && compacted.after < 10_000, `${compacted.before} to ${compacted.after}`);
  assert.deepEqual([one("Port the queue client"), one("Review the queue client benchmarks"), one("Check the message schema")].map(percent), [30, 49, 60]);
  assert.deepEqual(lines(one("Review the queue client tests"), "ran").map((l) => l.text), ["cd src/queue && ls", "Run the client tests"]);
  assert.equal(lines(one("Check the canary health"), "ran")[0].text, "echo https://example.com/health/queue");
  assert.deepEqual(lines(one("Port the queue client"), "ran").map((l) => l.tool), ["Read", "Read", "Read", "Edit", "Edit"]);
  // The schema agent's text is written for seconds, so a post shows its last 400 characters, and its start is in the middle of a sentence.
  let tail = null;
  const schema = one("Check the message schema");
  replay(recs["cards-8"].events, (e, v) => {
    const w = v.get(schema.id)?.doing?.writing;
    if (w && w.tail.length === 400 && !tail) tail = w.tail;
  });
  assert.ok(tail && !/^[A-Z]/.test(tail), `the tail starts inside a sentence: ${tail?.slice(0, 40)}`);
  assert.equal(view.get(schema.id).context.tokens, 600000);
});

test("cards-10: ten cards, two with the same name, a sentence said in three steps, 49 percent", () => {
  const { cards, named, one } = end("cards-10");
  assert.equal(cards.length, 10);
  assert.equal(named("Check the build").length, 2);
  const strip = lines(one("Check the menu bar strip"), "said");
  assert.deepEqual(strip.slice(0, 3).map((l) => l.text), Array(3).fill("Looking at the menu bar strip again."));
  assert.equal(percent(one("Check the menu bar strip")), 49);
  assert.deepEqual(cards.map((a) => a.model.split("-")[1]).sort(), ["haiku", "haiku", "haiku", "haiku", "opus", "opus", "sonnet", "sonnet", "sonnet", "sonnet"]);
});

test("cards-20: twenty agents at work at once", () => {
  const { cards } = end("cards-20");
  assert.equal(cards.length, 20);
  let most = 0;
  replay(recs["cards-20"].events, (e, v) => {
    most = Math.max(most, [...v.values()].filter((a) => a.parent === "main" && ["running", "waiting"].includes(a.status)).length);
  });
  assert.equal(most, 20);
  assert.ok(cards.every((a) => a.status === "finished"));
});

test("families: three levels, with 1, 3 and 8 agents of their own, two with one name, and eight that share words", () => {
  const { agents, cards, one, named } = end("families");
  const kids = (a) => agents.filter((b) => b.parent === a.id);
  assert.equal(cards.length, 3);
  assert.deepEqual(["Migrate the database layer", "Migrate the API layer", "Migrate the web client"].map((d) => kids(one(d)).length), [1, 3, 8]);
  // Two of the three agents of the API layer are both called "Port the report endpoints", and the first has an agent of its own.
  const [first, second] = named("Port the report endpoints");
  assert.deepEqual([kids(first).map((a) => a.description), kids(second).length], [["Check the report paging"], 0]);
  const paging = one("Check the report paging");
  assert.deepEqual([paging.parent, first.parent, one("Migrate the API layer").parent], [first.id, one("Migrate the API layer").id, "main"], "three levels below the main loop");
  assert.ok(kids(one("Migrate the web client")).every((a) => /^Update the .+ page$/.test(a.description)));
});
