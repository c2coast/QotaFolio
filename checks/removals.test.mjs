// The running app finishes what a removal could not. A person was told that the account's history and what version 1.0.0
// left of it are gone, and a full disk, a locked folder or a quit can leave some of it for later: the store keeps a note,
// and the launch and the quit work through it (app/accounts/RemovedAccounts.swift).
//
// The Swift tests hold that work on a bench that is put together by hand, because no test starts the runtime. So this rule
// reads where the runtime puts the same parts together, in the old tree: the launch and the quit each start the finishing,
// it is handed the files' folders of the edges, and the Mac's edges hold the real two. It reads the names and the order of
// the words, so a line it does not know is a breach even when it does the same.
import { swiftCode } from "./swift.mjs";
import { lineAt, read, report } from "./tree.mjs";

const RUNTIME = "Sources/App/Composition/Production/ProductionAppRuntime.swift";
const EDGES = "Sources/App/Composition/Production/AppEdges.swift";

const PARTS = [
  {
    path: RUNTIME,
    within: "func start()",
    needs: "accountLifecycle.finishRemovals()",
    fix: "Call it in the launch, so that a removal that an earlier run could not finish is finished.",
  },
  {
    path: RUNTIME,
    within: "func beginOrdinaryTermination() async",
    needs: "await accountLifecycle.beginOrdinaryShutdown()",
    fix: "Wait for it before the store closes, so that a removal pressed just before the quit is finished.",
  },
  {
    path: RUNTIME,
    within: "static func make(on edges: AppEdges, log: ProductionRedactingLogger) async -> ProductionAppRuntime",
    needs: "removed: RemovedAccounts(catalog: catalog, store: record, files: edges.legacyFiles, alerts: alerts, log: log)",
    fix: "Hand it the store, the edges' folders and the alerts, or a removal leaves the account in what is missing.",
  },
  {
    path: EDGES,
    within: "static func mac(identity: AppIdentity) -> AppEdges",
    needs: "legacyFiles: .left(identity.legacyFilesFolder(home: .homeDirectory), earlier: identity.legacySandboxFolder(home: .homeDirectory))",
    fix: "These are the two folders where version 1.0.0 and the builds before it left an account's name and history.",
  },
];

// The body of the function that this line opens, in code, with where it starts.
function body(code, opening) {
  const at = code.indexOf(`${opening} {`);
  if (at < 0) return null;
  const open = at + opening.length + 1;
  let depth = 0;
  for (let i = open; i < code.length; i++) {
    if (code[i] === "{") depth++;
    if (code[i] === "}" && --depth === 0) return { at, text: code.slice(open, i) };
  }
  return null;
}

const bare = (text) => text.replace(/\s+/g, "");

report(
  "the running app finishes removals",
  new Set(PARTS.map(({ path }) => path)).size,
  PARTS.flatMap(({ path, within, needs, fix }) => {
    const code = swiftCode(read(path));
    const found = body(code, within);
    if (!found) return [`${path}:1 has no \`${within}\`, where the running app finishes removals. Point this rule, checks/removals.test.mjs, at where it does now.`];
    return bare(found.text).includes(bare(needs)) ? [] : [`${path}:${lineAt(code, found.at)} does not say \`${needs}\` in this function. ${fix}`];
  }),
);
