# Opening hours on the branch pages

Somebody who looks up a branch of the library wants to know whether it is open now. Today its page says where it is and nothing else.

Read `style.md` first: it says how a page of ours reads.

## What has to be there

1. Each branch page shows the hours of the week, from the six files in `branches/`.
2. A page says that its branch is closed on a holiday, by the list in `holidays.json`.
3. `tests/hours.test.js` holds both on every branch.

## How

- Write the function that says whether a branch is open at a moment, in `hours.js`.
- Put it on each branch page. The pages are made by `render.js`, and `renderBranch` is the place.
- Whether a branch that closes for lunch shows one line or two is to be decided.
- Never ask a server for the hours.
- Have every page looked at by somebody who did not write it: `check-pages.workflow.js` does that.
