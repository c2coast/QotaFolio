// The one place where a check makes a temporary folder, and what removes it. All the folders of a process lie in one
// folder, qf-run.<eight letters>, in the Mac's temporary folder, and that one goes when the process ends. A process
// that is killed leaves it, and scratch.test.mjs, which every run of the checks runs, removes what such a run left once
// the folder's own date is more than a day old. That date changes only when something is added or removed directly in the
// folder, and a Mac can sleep through a run, so the limit is a day, which no run of this project lasts: tools/scratch.py
// says what was looked at. The Swift tests and tools have the same in kit/tests/Scratch.swift, and the scripts in tools/scratch.py: the
// names begin alike and one pattern knows them all, the day is the same, and the scripts' folders lie under /tmp.
// scratch-names.json holds the three to the same names and the same day.
//
// Why: until 31 December 2026 each test and each check made a folder of its own and most left it there, 12 GB in a day,
// until the Mac's disk was full.
import { randomInt } from "node:crypto";
import { lstatSync, mkdirSync, mkdtempSync, readdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

export const HOURS = 24;
// No vowel and no digit, so that no word and no date is a run's name.
const LETTERS = "BCDFGHJKLMNPQRSTVWXZ";
// Whether this whole name is one that this place or one of the other two gives.
export const isRun = (name) => /^qf-run\.(?:[a-z]+\.)?[BCDFGHJKLMNPQRSTVWXZ]{8}$/.test(name);

let run;

// A new, empty folder of the caller's own. The name is for a person who looks into the run's folder.
export function scratch(name) {
  if (!run) {
    run = join(tmpdir(), "qf-run." + Array.from({ length: 8 }, () => LETTERS[randomInt(LETTERS.length)]).join(""));
    mkdirSync(run, { mode: 0o700 });
    process.on("exit", () => {
      try {
        rmSync(run, { recursive: true, force: true });
      } catch {
        // A check does not fail for a folder that cannot go at this moment. A later run's sweep takes it.
      }
    });
  }
  return mkdtempSync(join(run, `${name}-`));
}

// Removes each folder directly in this one whose whole name is a run's and whose own date is more than so many hours old,
// and never a file or a link, and says how many went. A younger one stays, because it can be a run's that is at work.
export function sweep(folder, isOurs = isRun, hours = HOURS) {
  let gone = 0;
  for (const name of readdirSync(folder).filter(isOurs)) {
    const path = join(folder, name);
    try {
      const its = lstatSync(path); // the link's own, when the name is a link's
      if (!its.isDirectory() || Date.now() - its.mtimeMs <= hours * 3_600_000) continue;
      rmSync(path, { recursive: true, force: true });
      gone += 1;
    } catch {
      // Another run's sweep took it first, or macOS does not let it go. Neither is this run's to fail for.
    }
  }
  return gone;
}
