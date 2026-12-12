// A release holds no knob of a Debug build. Each knob is a name in the environment that a lane's launch sets, such as
// the recording the stage plays or the real updater that `qfv update` asks for, and the code that reads it compiles
// only into a Debug build. tools/release/no-stage.sh reads every export and refuses a binary that holds such a name.
// The rule finds every knob the app's Swift reads, a string literal that starts QOTAFOLIO_, and runs the release's own
// no-stage.sh on a scratch app whose binary holds that one name: each must be refused. A scratch app that holds none
// must pass, so a refusal is the knob's and not the scratch app's.
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { appFiles, lineAt, read, report } from "./tree.mjs";

const script = fileURLToPath(new URL("../tools/release/no-stage.sh", import.meta.url));
const BINARIES = ["Contents/MacOS/QotaFolio", "Contents/MacOS/qota", "Contents/Frameworks/QotaFolioKit.framework/QotaFolioKit"];

// The first place each knob is named, by its name.
const knobs = new Map();
const sources = appFiles.filter((p) => p.endsWith(".swift") && !/(^|\/)tests\/|Tests\//.test(p));
for (const path of sources) {
  const text = read(path);
  for (const m of text.matchAll(/"(QOTAFOLIO_[A-Z0-9_]+)/g)) {
    if (!knobs.has(m[1])) knobs.set(m[1], `${path}:${lineAt(text, m.index)}`);
  }
}

// A scratch app whose QotaFolio binary holds `word`, or nothing, and what no-stage.sh says of it.
function verdict(word) {
  const app = join(mkdtempSync(join(tmpdir(), "qf-no-stage-")), "QotaFolio.app");
  try {
    for (const binary of BINARIES) {
      mkdirSync(join(app, binary, ".."), { recursive: true });
      writeFileSync(join(app, binary), binary.endsWith("MacOS/QotaFolio") && word ? `a binary that holds ${word} in a string\n` : "a binary\n");
    }
    return spawnSync("bash", [script, app], { encoding: "utf8" });
  } finally {
    rmSync(join(app, ".."), { recursive: true, force: true });
  }
}

const clean = verdict(null);
const breaches = clean.status === 0 ? [] : [`tools/release/no-stage.sh:1 refuses an app that holds no knob: ${clean.stderr.trim()}. A refusal must name a knob.`];
for (const [knob, where] of knobs) {
  if (verdict(knob).status !== 1) {
    breaches.push(`${where} reads the knob ${knob}, and tools/release/no-stage.sh lets a release that holds it pass. Name it in the script's pattern.`);
  }
}
report(`every knob a Debug build reads is refused in a release (${[...knobs.keys()].join(", ")})`, sources.length, breaches);
