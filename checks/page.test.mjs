// Every session reads CLAUDE.md whole, so it is a map and not a manual. It grows by itself, because each change adds
// its own detail to it. The detail of a rule belongs at the head of the check that holds it, the detail of a type at
// the head of its file, and the detail of a proof in a recipe of the verify skill. So the page has a budget.
import { read, report } from "./tree.mjs";

const PAGE = "CLAUDE.md";
const BUDGET = 29_000;

const { length } = read(PAGE);
report(
  `the budget of ${BUDGET} characters`,
  1,
  length <= BUDGET
    ? []
    : [
        `${PAGE}:1 has ${length} characters, over the budget of ${BUDGET}. Move a detail, first of all what your change added, ` +
          "to the head of the code or the check it describes, or to a recipe of the verify skill, and leave its name here. Do not raise the budget to fit a detail.",
      ],
);
