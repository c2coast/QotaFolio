// What a person can do to an account is written once, in app/accounts/actions/. The card in the panel, its menu,
// VoiceOver's actions on a line, a row in Settings and the Health list each press AccountPresses, which does the work and
// gives back what came of it, and each asks and answers in its own way. Before that the panel and Settings had a copy
// each, whose end was the same call and whose sentences and checks could drift apart, and hardly a test reached either.
//
// So nothing else asks the coordinator to sign an account in again or to remove it, or the list to rename or reorder. The
// coordinator, the list, the tests and the tools name the calls. The rule reads the old tree too, because the places that
// press are in it.
//
// It knows AccountPresses by the name `presses`, which every place gives it: `presses.rename` is the way to rename.
import { swiftCode } from "./swift.mjs";
import { appFiles, lineAt, read, report } from "./tree.mjs";

const OWNERS = /^app\/accounts\/(actions|lifecycle)\/|^app\/accounts\/AccountCatalog(ing)?\.swift$|(^|\/)tests\/|^tools\//;
const CALLS = [
  // The coordinator's, by names that nothing else has. The protocol declares them.
  { pattern: /(?<!\bfunc\s+)\b(beginReauth|removeAccount)\b/g, press: { beginReauth: "reconnect", removeAccount: "remove" } },
  // The list's, on a value: a name before the dot that starts small, or the end of a call. A case of an enum is not one.
  { pattern: /(?:(?<!\w)(?!presses\b)[a-z]\w*|[)\]])[?!]?(?:\s*\n\s*)?\.(rename|reorder)\b/g, press: { rename: "rename", reorder: "move, and then write" } },
];

const sources = appFiles.filter((p) => p.endsWith(".swift") && !OWNERS.test(p));
report(
  "what a person can do to an account is done through AccountPresses",
  sources.length,
  sources.flatMap((p) => {
    const code = swiftCode(read(p));
    return CALLS.flatMap(({ pattern, press }) =>
      [...code.matchAll(pattern)].map((m) => {
        const at = m.index + m[0].length - m[1].length;
        return `${p}:${lineAt(code, at)} calls ${m[1]} itself. Ask \`AccountPresses\`: ${press[m[1]]}. It gives back what came of it, and the place answers.`;
      }),
    );
  }),
);
