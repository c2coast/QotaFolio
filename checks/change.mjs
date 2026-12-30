// What this branch changes from main, as git says it. `make proofs` and the page's rule both read it.
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../", import.meta.url));
const git = (tree, ...args) => execFileSync("git", args, { cwd: tree, stdio: ["ignore", "pipe", "ignore"] }).toString();

// The last commit that this branch shares with main. While a merge is open, what it brings in counts as the branch's:
// the files hold it already and HEAD does not. Undefined where git finds none, as in a clone of one branch.
export function base(tree = root) {
  for (const main of ["origin/main", "main"]) {
    for (const merging of [["MERGE_HEAD"], []]) {
      try {
        return git(tree, "merge-base", main, "HEAD", ...merging).trim();
      } catch {}
    }
  }
}

// Every path that differs from that commit, committed or not, with every new file git would commit. A file that
// moved is two paths, the old and the new. Undefined where there is no base.
export function changed() {
  const from = base();
  if (!from) return undefined;
  const paths = (text) => text.split("\0").filter(Boolean);
  const differs = paths(git(root, "diff", "--name-only", "--no-renames", "-z", from));
  const added = paths(git(root, "ls-files", "-z", "--others", "--exclude-standard"));
  return [...new Set([...differs, ...added])].sort();
}

// A file's text at that commit. It throws when git cannot read it, so that no rule passes on a text nobody read.
export const before = (path) => git(root, "show", `${base()}:${path}`);

// The first line of `now`, counted from 1, that holds a sentence `was` does not, or undefined. A line of a page is a
// paragraph or an item, so its sentences are compared and not the line: one can leave, and the rest is not new.
export function newSentence(was, now) {
  const sentences = (line) => line.replace(/^- /, "").split(/(?<=\.(?:\*\*)?)\s+/).filter(Boolean);
  const old = new Set(was.split("\n").flatMap(sentences));
  const at = now.split("\n").findIndex((line) => sentences(line).some((sentence) => !old.has(sentence)));
  return at < 0 ? undefined : at + 1;
}
