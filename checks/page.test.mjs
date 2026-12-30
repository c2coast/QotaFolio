// CLAUDE.md is in every session, whatever its task. A sentence about one part of the product is paid for by every
// session and needed by few, and it is false as soon as that part changes. So a branch that changes
// the product or its tools adds nothing to the page: it may take sentences out, and it may not put one in. What the
// change built is said where a session that works on it reads it: at the head of its code, in the breach of its rule,
// in its row of checks/proofs.json.
import { before, changed } from "./change.mjs";
import { read, report } from "./tree.mjs";

const PAGE = "CLAUDE.md";
const BUILT = ["Sources/", "kit/", "app/", "providers/", "plugin/", "deck/", "design/", "recordings/", "Assets/", "tools/", "project.yml", "project-providers.yml"];

// A line of the page is a paragraph or an item, and it holds several sentences. So the page is compared by its
// sentences: one can leave its paragraph, and the rest of the paragraph is not new.
const sentences = (line) => line.replace(/^- /, "").split(/(?<=\.(?:\*\*)?)\s+/).filter(Boolean);

const paths = changed();
const was = paths?.includes(PAGE) ? before(PAGE) : undefined;
const built = (paths ?? []).filter((path) => BUILT.some((prefix) => path.startsWith(prefix)));
const breaches = [];
if (was !== undefined && built.length > 0) {
  const old = new Set(was.split("\n").flatMap(sentences));
  const line = read(PAGE).split("\n").findIndex((text) => sentences(text).some((sentence) => !old.has(sentence)));
  if (line >= 0) {
    const more = built.length > 1 ? ` and ${built.length - 1} more` : "";
    breaches.push(
      `${PAGE}:${line + 1} holds a new sentence, in a branch that also changes ${built[0]}${more}. The page holds what every session needs whatever its task, ` +
        "so a change to the product or its tools adds nothing to it. Say what the change built at the head of its code, in the breach of its rule in checks/, " +
        "or in its row of checks/proofs.json. If the change made a sentence of the page untrue, take the sentence out. " +
        "If every session still needs it in other words, write it in a pull request that changes the page and not the product.",
    );
  }
}
report(paths ? "the page gains no sentence from a change to the product, which" : "git finds no commit that this branch shares with main, so nobody judged the page, and the rule", 1, breaches);
