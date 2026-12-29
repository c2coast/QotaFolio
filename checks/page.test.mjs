// Every session reads CLAUDE.md whole, so it is a map and not a manual. It was cut to under 10 KB on 9 December 2026
// and was 56 KB four days later, because each change added its own detail to it. The detail of a rule belongs at the
// head of the check that holds it, the detail of a type at the head of its file, and the detail of a proof in a recipe
// of the verify skill. So the page has a budget, a little above its size when the rule was written.
import { lineAt, read, report } from "./tree.mjs";

const PAGE = "CLAUDE.md";
const BUDGET = 29_000;

const text = read(PAGE);
report(
  `the budget of ${BUDGET} characters`,
  1,
  text.length <= BUDGET
    ? []
    : [
        `${PAGE}:${lineAt(text, BUDGET)} is where the page passes its budget of ${BUDGET} characters: it has ${text.length}. ` +
          "Move a detail to the head of the code or the check it describes, or to a recipe of the verify skill, and leave its name here. Do not raise the budget to fit a detail.",
      ],
);
