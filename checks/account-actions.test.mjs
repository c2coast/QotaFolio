// What a person can do to an account is written once, in app/accounts/actions/: AccountPresses does the work of each press
// and gives back what came of it, and each place that offers one asks and answers in its own way. A second copy would drift
// from the first in its checks and sentences, and no test reaches a view.
//
// So nothing else asks the coordinator to sign an account in again or to remove it, the list to rename or reorder, or the
// store of hidden accounts to show or hide one. The code that does each, the tests and the tools name the calls. The rule
// reads the old tree too, because the places that press are in it. beginAddFlow is not among the calls: a failed step of the
// sign-in form offers to add the account as a new one, which is the form's own.
//
// It knows AccountPresses by the name `presses`, which every place gives it: `presses.rename` is the way to rename.
import { swiftCode } from "./swift.mjs";
import { appFiles, lineAt, read, report } from "./tree.mjs";

const EVERYWHERE = /^app\/accounts\/actions\/|(^|\/)tests\/|^tools\//;
const CALLS = [
  // The coordinator's, by names that nothing else has. The protocol declares them.
  { owners: /^app\/accounts\/lifecycle\//, pattern: /(?<!\bfunc\s+)\b(beginReauth|removeAccount)\b/g, press: { beginReauth: "reconnect", removeAccount: "remove" } },
  // The list's, on a value: a name before the dot that starts small or with _ or $, or the end of a call. A case of an enum is not one.
  {
    owners: /^app\/accounts\/(lifecycle\/|AccountCatalog(ing)?\.swift$)/,
    pattern: /(?:(?<![\w$])(?!presses\b)[a-z_$][\w$]*|[)\]])[?!]?(?:\s*\n\s*)?\.(rename|reorder)\b/g,
    press: { rename: "rename", reorder: "move, and then write" },
  },
  // The store's of hidden accounts, by a name that nothing else has.
  { owners: /^app\/accounts\/hidden\//, pattern: /(?<!\bfunc\s+)\b(setVisible)\b/g, press: { setVisible: "setShown" } },
];

const sources = appFiles.filter((p) => p.endsWith(".swift") && !EVERYWHERE.test(p));
report(
  "an account is signed in again, removed, renamed, reordered, shown and hidden through AccountPresses",
  sources.length,
  sources.flatMap((p) => {
    const code = swiftCode(read(p));
    return CALLS.filter(({ owners }) => !owners.test(p)).flatMap(({ pattern, press }) =>
      [...code.matchAll(pattern)].map((m) => {
        const at = m.index + m[0].length - m[1].length;
        return `${p}:${lineAt(code, at)} calls ${m[1]} itself. Press it through \`AccountPresses\`: ${press[m[1]]}.`;
      }),
    );
  }),
);
