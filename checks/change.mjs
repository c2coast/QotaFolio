// What this branch changes from main, as git says it. `make proofs` and the page's rule both read it.
import { execFileSync } from "node:child_process";

const root = new URL("../", import.meta.url);
const git = (...args) => execFileSync("git", args, { cwd: root, stdio: ["ignore", "pipe", "ignore"] }).toString();

// The last commit that this branch shares with main. Undefined where git finds none, as in a clone of one branch.
export function base() {
  for (const main of ["origin/main", "main"]) {
    try {
      return git("merge-base", "HEAD", main).trim();
    } catch {}
  }
}

// Every path that differs from that commit, committed or not, with every new file git would commit. A file that
// moved is two paths, the old and the new. Undefined where there is no base.
export function changed() {
  const from = base();
  if (!from) return undefined;
  const paths = (text) => text.split("\0").filter(Boolean);
  const differs = paths(git("diff", "--name-only", "--no-renames", "-z", from));
  const added = paths(git("ls-files", "-z", "--others", "--exclude-standard"));
  return [...new Set([...differs, ...added])].sort();
}

// A file's text at that commit. Undefined if the commit holds no such file.
export function before(path) {
  try {
    return git("show", `${base()}:${path}`);
  } catch {}
}
