// The vault is the one code in the new tree that touches the Keychain. Every other file reaches a sign-in
// through the vault, so each sign-in has one keeper, and a change to where the sign-ins live is a change
// to one folder.
import { imports, swiftCode } from "./swift.mjs";
import { files, lineAt, read, report } from "./tree.mjs";

const VAULT = "app/vault/";
// The reader of panes imports Security to read its own signature, so that a build under the release's identifier that
// is not the signed release never asks about Accessibility. Its calls are held like every other file's.
const SIGNATURE = "app/outside/iterm2/panes/";
const CALLS = /\b(SecItem\w+|SecKeychain\w*|kSec\w+)\b/g;
const FIX = "Only the vault touches the Keychain. Ask the vault in app/vault/, which keeps every sign-in.";

const sources = files.filter((p) => p.endsWith(".swift") && !p.startsWith(VAULT));
report(
  "the Keychain outside the vault",
  sources.length,
  sources.flatMap((p) => {
    const code = swiftCode(read(p));
    const found = [
      ...imports(code)
        .filter(({ module }) => module === "Security" && !p.startsWith(SIGNATURE))
        .map(({ index }) => ({ index, what: "imports Security" })),
      ...[...code.matchAll(CALLS)].map((m) => ({ index: m.index, what: `uses ${m[1]}` })),
    ];
    return found.sort((a, b) => a.index - b.index).map(({ index, what }) => `${p}:${lineAt(code, index)} ${what}. ${FIX}`);
  }),
);
