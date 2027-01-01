// When a work runs out of its account, on one hour's work that takes four points of a week and five of a window for each.
import assert from "node:assert/strict";
import { test } from "node:test";
import { lay, room } from "../board/room.mjs";

const HOUR = 3600e3, now = new Date(2026, 5, 1, 9, 0).getTime();
const drawing = {
  jobs: [{ id: "J1", does: "sew the sails", steps: 360, times: { n: 1 } }, { id: "J2", does: "raise them", steps: 360, needs: ["J1"], times: { n: 1 } }],
  crew: [{ id: "C1", jobs: ["J1"], by: "subagent", model: "opus", effort: "high", count: 1, after: [] }, { id: "C2", jobs: ["J2"], by: "subagent", model: "opus", effort: "high", count: 1, after: [] }],
};
const price = { week: [{ of: "Workshop", likely: 0.08, by: { opus: 0.08 } }], total: { likely: 8 }, crew: { C1: { units: 4 }, C2: { units: 4 } } };
const account = (left) => ({ now, name: "Workshop", session: { left, resets: now + 2 * HOUR, perWeek: 5 }, week: { left: 50, resets: now + 72 * HOUR }, own: null });

test("a job waits for the one it needs, and a step at high is ten seconds", () => {
  assert.deepEqual(lay(drawing, now).map((r) => [r.id, (r.from - now) / HOUR, (r.to - now) / HOUR]), [["C1 J1", 0, 1], ["C2 J2", 1, 2]]);
});

test("a window with ten points left is used up at half an hour, and what stood half done is named", () => {
  // J1 takes 4 points of the week and so 20 of the window in its hour: 10 of them are gone at 9:30.
  const { stops, says } = room(drawing, price, account(10));
  assert.equal(stops.length, 1);
  assert.equal(stops[0].until, now + 2 * HOUR);
  assert.ok(Math.abs(stops[0].at - (now + HOUR / 2)) <= 60e3);
  assert.deepEqual(stops[0].half, ["C1 J1"]);
  // It opens at 11:00. Half an hour of J1 is left, and the hour of J2.
  assert.match(says[0], /^Started 09:00, with agents at work without a pause, it is over about 12:(29|30|31)\.$/);
  assert.match(says[1], /^The five-hour window is used up about 09:(29|30|31) and opens again 11:00\. Half done then: C1 \(sew the sails\)\.$/);
});

test("a work that fits says that it runs into no limit", () => {
  assert.equal(room(drawing, price, account(100)).says.at(-1), "It runs into no limit of the account on the way.");
});

test("the lead's handling of a line is held against the limit with it", () => {
  const handled = { ...price, crew: { C1: { units: 3, handling: 1 }, C2: { units: 3, handling: 1 } } };
  assert.deepEqual(room(drawing, handled, account(10)).stops, room(drawing, price, account(10)).stops);
});

test("a work that is over in a minute and needs more than is left is stopped in that minute", () => {
  const short = { jobs: [{ id: "J1", does: "sort the nails", steps: 5, times: { n: 1 } }], crew: [drawing.crew[0]] };
  const { stops, over } = room(short, { ...price, week: [{ of: "Workshop", likely: 0.104 }], crew: { C1: { units: 8 } } }, account(1));   // 10.4 points are 52 of the window
  assert.deepEqual(stops.map((s) => [s.of, s.half, s.at < now + 2e3]), [["window", ["C1 J1"], true]]);
  assert.ok(over > now + 2 * HOUR);
});

test("a model's own week is held against what the work takes on that model, whatever is left of it", () => {
  const own = (left) => ({ ...account(100), own: { model: "fable", left, perWeek: 2 } });
  const mixed = { ...price, week: [{ of: "Workshop", likely: 0.08, by: { opus: 0.02, fable: 0.06 } }], crew: { C1: { units: 4, model: "fable" }, C2: { units: 4, model: "opus" } } };
  // Six points of the week on Fable are twelve of its own.
  assert.equal(room(drawing, mixed, own(5)).says.at(-1), "Fable has a week of its own, with 5% left, and this work would need about 12% of it, for C1.");
  assert.equal(room(drawing, mixed, own(13)).says.at(-1), "It runs into no limit of the account on the way.");
  const large = { ...mixed, week: [{ of: "Workshop", likely: 0.58, by: { opus: 0.02, fable: 0.56 } }] };
  assert.match(room(drawing, large, { ...own(100), session: null, week: { left: 100, resets: now + 72 * HOUR } }).says.at(-1), /^Fable .* with 100% left, .* about 112% of it/);
});

test("steps that the price turned to another effort take the time of that effort", () => {
  const [at] = lay(drawing, now, { crew: { C1: { stepsEach: 900, effort: "max" } } });
  assert.equal(at.to - at.from, 900 * 16e3);
});

test("a work that programs do runs into nothing", () => {
  const [says] = room(drawing, { week: null, total: { likely: 0 }, crew: {} }, account(0)).says;
  assert.equal(says, "No agent does any of it, so no limit of the account stands in its way.");
});
