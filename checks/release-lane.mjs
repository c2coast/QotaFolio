// The lane's scratch tree, which release.test.mjs and release-go.test.mjs run the lane's own scripts on. The two files
// run side by side, so make check waits for the slower of them and not for both.
import { execFileSync, spawnSync } from "node:child_process";
import { chmodSync, cpSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { scratch as folder } from "./scratch.mjs";

export const git = (cwd, ...args) =>
  execFileSync("git", args, { cwd, encoding: "utf8", env: { ...process.env, GIT_AUTHOR_NAME: "t", GIT_AUTHOR_EMAIL: "t@t", GIT_COMMITTER_NAME: "t", GIT_COMMITTER_EMAIL: "t@t" } }).trim();

// A scratch tree holding the lane as it is, version 1.14.0 build 240, committed on main, with origin a bare repository
// in the same folder, the public feed at build 230 and the output of an archive in place.
export function scratch({ withNotes = true } = {}) {
  const dir = folder("release");
  const tree = join(dir, "tree");
  mkdirSync(join(tree, "tools/release"), { recursive: true });
  mkdirSync(join(tree, "docs/release/notes"), { recursive: true });
  for (const f of ["ship.sh", "publish.sh", "sparkle.sh", "no-stage.sh", "libraries.sh", "plugin-copy.sh"]) cpSync(new URL(`../tools/release/${f}`, import.meta.url), join(tree, "tools/release", f));
  cpSync(new URL("../docs/release/RELEASE-PAGE.md", import.meta.url), join(tree, "docs/release/RELEASE-PAGE.md"));
  const sparkle = readFileSync(new URL("../tools/release/sparkle.sh", import.meta.url), "utf8").match(/^SPARKLE_VERSION=(\S+)$/m)[1];
  writeFileSync(
    join(tree, "project.yml"),
    `packages:\n  Sparkle: { url: https://github.com/sparkle-project/Sparkle, exactVersion: ${sparkle} }\n`,
  );
  writeFileSync(join(tree, "project-version.yml"), `settings:\n  base:\n    MARKETING_VERSION: "1.14.0"\n    CURRENT_PROJECT_VERSION: "240"\n`);
  if (withNotes) writeFileSync(join(tree, "docs/release/notes/1.14.0.md"), "Updates now arrive by themselves.\n");
  git(dir, "init", "-q", "--bare", "remote.git");
  writeFileSync(join(tree, ".gitignore"), ".artifacts/\n");
  git(tree, "init", "-q", "-b", "main");
  git(tree, "remote", "add", "origin", join(dir, "remote.git"));
  git(tree, "add", "-A");
  git(tree, "commit", "-q", "-m", "release 1.14.0");
  git(tree, "push", "-q", "origin", "main");
  const out = join(tree, ".artifacts/release/1.14.0-240");
  mkdirSync(join(out, "QotaFolio.xcarchive/dSYMs"), { recursive: true });
  writeFileSync(join(out, "QotaFolio.xcarchive/dSYMs/a"), "a");
  writeFileSync(join(out, "QotaFolio-1.14.0.zip"), "zip");
  writeFileSync(join(out, "appcast.xml"), "<rss/>");
  writeFileSync(join(out, "commit"), `${git(tree, "rev-parse", "HEAD")}\n`);
  writeFileSync(join(dir, "feed.xml"), "<item><sparkle:version>230</sparkle:version></item>");
  writeFileSync(
    join(dir, "ship.env"),
    ["KEY_PATH=x", "KEY_ID=x", "ISSUER=x", "TEAM=x", "SPARKLE_ACCOUNT=x", "REPO_SLUG=scratch/QotaFolio", `FEED_URL=file://${join(dir, "feed.xml")}`].join("\n"),
  );
  mkdirSync(join(dir, "bin"));
  // A gh that writes down each call and keeps one release's state in a file: none, a draft (true) or published
  // (false). With the file fail-edit present, publishing fails, as a network that drops halfway would.
  writeFileSync(
    join(dir, "bin/gh"),
    [
      "#!/bin/bash",
      `echo "$*" >> "${dir}/gh.log"`,
      `state="${dir}/release.state"`,
      'case "$1 $2" in',
      '  "release view") [ -f "$state" ] || exit 1; [[ "$*" == *--json* ]] && cat "$state"; exit 0;;',
      '  "release create") echo true > "$state";;',
      `  "release edit") [ -f "${dir}/fail-edit" ] && exit 1; echo false > "$state";;`,
      "esac",
      "exit 0",
    ].join("\n") + "\n",
  );
  chmodSync(join(dir, "bin/gh"), 0o755);
  // A security that reads no Keychain: the key's item is the file key-item, the keychain's dump is the file dump,
  // and each dump is written down. A codesign that names the code hash in the file cdhash.
  writeFileSync(
    join(dir, "bin/security"),
    [
      "#!/bin/bash",
      'case "$1" in',
      `  find-generic-password) cat "${dir}/key-item" 2>/dev/null || exit 44;;`,
      `  dump-keychain) echo "$*" >> "${dir}/dumps.log"; cat "${dir}/dump" 2>/dev/null;;`,
      "  *) exit 1;;",
      "esac",
    ].join("\n") + "\n",
  );
  writeFileSync(join(dir, "bin/codesign"), `#!/bin/bash\n[ -f "${dir}/cdhash" ] && echo "CDHash=$(cat "${dir}/cdhash")" >&2\nexit 0\n`);
  for (const f of ["security", "codesign"]) chmodSync(join(dir, "bin", f), 0o755);
  writeFileSync(join(dir, "key-item"), 'keychain: "/tmp/scratch.keychain-db"\n    "acct"<blob>="x"\n');
  const env = { ...process.env, HOME: dir, QOTAFOLIO_SHIP_ENV: join(dir, "ship.env"), PATH: `${join(dir, "bin")}:${process.env.PATH}` };
  const lane = (...args) => spawnSync("bash", [join(tree, "tools/release/ship.sh"), ...args], { env, encoding: "utf8" });
  const go = () => spawnSync("bash", [join(out, "go.sh")], { env, encoding: "utf8", cwd: tree });
  return { dir, tree, out, lane, go };
}
