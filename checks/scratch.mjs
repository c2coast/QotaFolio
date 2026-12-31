// The one place where a check makes a temporary folder, and what removes it. All the folders of a process lie in one
// folder, qf-run.<six characters>, in the Mac's temporary folder, and that one goes when the process ends. A process
// that is killed leaves it, and scratch.test.mjs, which every run of the checks runs, removes what such a run left once
// it is older than HOURS. The Swift tests and tools have the same in kit/tests/Scratch.swift, and the scripts in
// tools/scratch.py, with the same name and the same hours.
//
// Why: until 31 December 2026 each test and each check made a folder of its own and most left it there, 12 GB in a day,
// until the Mac's disk was full.
import { lstatSync, mkdtempSync, readdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

export const MARK = "qf-run.";
export const HOURS = 3;

let run;

// A new, empty folder of the caller's own. The name is for a person who looks into the run's folder.
export function scratch(name) {
  if (!run) {
    run = mkdtempSync(join(tmpdir(), MARK));
    process.on("exit", () => rmSync(run, { recursive: true, force: true }));
  }
  return mkdtempSync(join(run, `${name}-`));
}

// Removes what stands directly in the folder, has such a name and was last changed more than HOURS ago. It goes by age
// alone, because a younger one can be a run's that is at work, and says how many went.
export function sweep(folder, isOurs = (name) => name.startsWith(MARK)) {
  let gone = 0;
  for (const name of readdirSync(folder).filter(isOurs)) {
    const path = join(folder, name);
    try {
      if (Date.now() - lstatSync(path).mtimeMs <= HOURS * 3_600_000) continue;
      rmSync(path, { recursive: true, force: true });
      gone += 1;
    } catch {
      // Another run's sweep took it first, or macOS does not let it go. Neither is this run's to fail for.
    }
  }
  return gone;
}
