// CLAUDE.md is in every session, whatever its task. A sentence about one part of the product is paid for by every
// session and needed by few, and it is false as soon as that part changes. So a branch that changes the product or its
// tools adds nothing to the page: it may take sentences out, and it may not put one in. What the change built is said
// where a session that works on it reads it: at the head of its code, in the breach of its rule, in its row of
// checks/proofs.json.
import { before, changed, newSentence } from "./change.mjs";
import { read, report } from "./tree.mjs";

const PAGE = "CLAUDE.md";
// Every folder is the product or its tools, a new one too, but these.
const NEITHER = ["checks/", "docs/", ".claude/"];
const built = (path) => /^project[\w-]*\.yml$/.test(path) || (path.includes("/") && !NEITHER.some((folder) => path.startsWith(folder)));

const paths = changed();
const product = (paths ?? []).filter(built);
const line = paths?.includes(PAGE) && product.length > 0 ? newSentence(before(PAGE), read(PAGE)) : undefined;
const more = product.length > 1 ? ` and ${product.length - 1} more` : "";
report(
  paths ? "the page gains no sentence from a change to the product, which" : "git finds no commit that this branch shares with main, so nobody judged the page, and the rule",
  1,
  line === undefined
    ? []
    : [
        `${PAGE}:${line} holds a new sentence, in a branch that also changes ${product[0]}${more}. The page holds what every session needs whatever its task, ` +
          "so a change to the product or its tools adds nothing to it. Say what the change built at the head of its code, in the breach of its rule in checks/, " +
          "or in its row of checks/proofs.json. If the change made a sentence of the page untrue, take the sentence out. " +
          "If every session still needs it in other words, write it in a pull request that changes the page and not the product.",
      ],
);
