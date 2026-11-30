// Swift 6.4 infers an actor's isolation from the protocols that its declaration lists, and from a nonisolated
// protocol it infers a nonisolated that it then refuses on an actor: "'nonisolated' modifier cannot be applied
// to this declaration". It does so only in some batches of files, so a build that passes fails once a file is
// added, a new provider's sign-in included. An actor whose conformances are in an extension infers nothing.
import { swiftCode } from "./swift.mjs";
import { files, lineAt, read, report } from "./tree.mjs";

const swift = files.filter((p) => p.endsWith(".swift"));
report(
  "the conformances of an actor in an extension",
  swift.length,
  swift.flatMap((p) => {
    const code = swiftCode(read(p));
    return [...code.matchAll(/\bactor\s+(\w+)\s*:\s*([^{]+?)\s*\{/g)].map(
      ([, name, conformances], i, all) =>
        `${p}:${lineAt(code, all[i].index)} lists the conformances of the actor ${name} in its declaration, which Swift refuses in some builds. Write actor ${name} {, and beside it extension ${name}: ${conformances} {}.`,
    );
  }),
);
