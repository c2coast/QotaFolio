// The reading of a body of work, on a small one whose answers are read off it by hand.
import assert from "node:assert/strict";
import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";
import { take } from "../board/take.mjs";
import { scratch } from "./scratch.mjs";

test("what a plan orders, counts, leaves open and names is read off it, each with its line", () => {
  const work = scratch("board");
  mkdirSync(join(work, "feeds"));
  for (const name of ["a", "b", "c"]) writeFileSync(join(work, "feeds", `${name}.json`), "{}");
  writeFileSync(join(work, "style.md"), "# Style\n\n- Never shout.\n");
  writeFileSync(join(work, "plan.md"), [
    "# Titles",                                                           // 1
    "",
    "Read `style.md` first.",                                             // 3
    "",
    "- [x] The reader stands.",                                           // 5
    "- [ ] Give each of the four feeds in `feeds/` a title.",             // 6
    "- [ ] Whether a feed has one title or two is to be decided.",        // 7
    "- [ ] Write `titles.js`.",                                           // 8
  ].join("\n"));
  const words = [{ at: 1767225600, text: "Give them titles." }];
  const { intake, page } = take({ paths: [join(work, "plan.md")], root: work, words });

  assert.deepEqual(intake.sources.map((s) => [s.id, s.role, s.level, s.namedBy]), [["S0", "asked", "asked", undefined], ["S1", "work", "work", null], ["S2", "work", "work", "S1:3"]]);
  assert.deepEqual(intake.items.filter((i) => i.form === "checkbox").map((i) => [i.line, i.done]), [[5, true], [6, false], [7, false], [8, false]]);
  assert.deepEqual(intake.items.filter((i) => i.rule).map((i) => i.text), ["Never shout."]);
  assert.deepEqual(intake.claims.map((c) => [c.at, c.says, c.got, c.holds]), [["S1:6", "four feeds", 3, false]]);
  assert.deepEqual(intake.open.map((o) => o.at), ["S1:7"]);
  assert.deepEqual(intake.names.filter((n) => n.kind === "path").map((n) => [n.word, n.found, n.count]), [["style.md", true, undefined], ["feeds/", true, undefined], ["titles.js", null, undefined]]);
  assert.match(page, /^# What the person asked, in his own words\n\n- S0:1, .*: Give them titles\.\n\n# What came in\n/);
  assert.match(page, /\n- S1:6 "four feeds", and to count .* gives 3\.\n/);
});

test("nothing that can be read is an error that says what stands there, and never an empty page", () => {
  const work = scratch("board");
  writeFileSync(join(work, "data.csv"), "1");
  assert.throws(() => take({ paths: [work], root: work }), /has no page of text at its top\. It holds data\.csv\./);
  assert.throws(() => take({ paths: [join(work, "no.md")], root: work }), /^Error: Nothing stands at /);
});

test("a sentence that only speaks of what is open leaves nothing open", () => {
  const { intake } = take({ text: "Say what is open before what is closed.\n\nA branch is open from nine.\n\nThe colour is still open.", root: scratch("board") });
  assert.deepEqual(intake.open.map((o) => o.says), ["The colour is still open."]);
});
