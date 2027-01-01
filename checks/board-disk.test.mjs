// The one gate on what the board opens. A body of work can be a stranger's, and the files it names a person's.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { chmodSync, existsSync, mkdirSync, realpathSync, symlinkSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";
import { take } from "../board/take.mjs";
import { openDisk } from "../board/take/disk.mjs";
import { host } from "../board/host.mjs";
import { walk } from "../board/path.mjs";
import { sizesIn } from "../board/price.mjs";
import { headSends, sendsTo } from "../board/take/read.mjs";
import { scratch } from "./scratch.mjs";

const put = (folder, files) => {
  for (const [name, text] of Object.entries(files)) {
    mkdirSync(join(folder, name, ".."), { recursive: true });
    writeFileSync(join(folder, name), text);
  }
};

test("a file with a name that secrets go by is sized and never opened, whoever names it, and under another name too", () => {
  const work = scratch("board");
  put(work, { "plan.md": "Read `.env`, `notes.md` and `deploy.pem` first.", ".env": "KEY=quince", "deploy.pem": "quince", "id_rsa": "quince" });
  symlinkSync(".env", join(work, "notes.md"));
  const { intake, page } = take({ paths: [join(work, "plan.md")], root: work });
  assert.deepEqual(intake.sources.map((s) => s.id), ["S1"]);
  assert.ok(!JSON.stringify(intake).includes("quince") && !page.includes("quince"));
  assert.deepEqual(intake.unread.map((u) => [u.why, u.chars]), [["secret", 10], ["secret", 10], ["secret", 6]]);
  assert.match(page, /its name is one that secrets go by, 3/);
  const disk = openDisk({ root: work }), key = disk.look(join(work, "id_rsa"));
  key.grant();
  assert.equal(key.read(), null);
});

test("a file outside the work's folder is opened when the work orders it read, and not when it only names it", () => {
  const all = scratch("board"), work = join(all, "work");
  put(all, { "work/plan.md": "Read `../rules.md` first.\n\nThe other team keeps `../diary.md`.", "rules.md": "# Rules", "diary.md": "# Quince" });
  const { intake } = take({ paths: [join(work, "plan.md")], root: work });
  assert.deepEqual(intake.sources.map((s) => s.path.split("/").at(-1)), ["plan.md", "rules.md"]);
  assert.ok(!JSON.stringify(intake).includes("Quince"));
});

test("a folder that may not be read is said, and not taken for an empty one", () => {
  const work = scratch("board");
  put(work, { "plan.md": "Go through `closed/` and `bare/`.", "closed/a.md": "a", "bare/.DS_Store": "" });
  chmodSync(join(work, "closed"), 0);
  const { intake, page } = take({ paths: [join(work, "plan.md")], root: work });
  chmodSync(join(work, "closed"), 0o700);
  assert.deepEqual(intake.refused, [join(work, "closed")]);
  assert.match(page, /## Could not be read\n\n.*not to say that they are empty: closed\./);
  assert.match(page, /Folders, with the entries of each: bare 0\n/);
});

// A home folder of our own, with every folder that is listed written down.
const inHome = (files, body) => {
  const home = scratch("board"), was = host.home, list = host.list, listed = new Set();
  put(home, files);
  Object.assign(host, { home, list: (path) => (existsSync(path) && listed.add(realpathSync.native(path).replace(realpathSync.native(home), "~")), list(path)) });
  try {
    body(home, listed);
  } finally {
    Object.assign(host, { home: was, list });
  }
};
const PRIVATE = { "Documents/skills/quince/SKILL.md": "# Quince", "Documents/diary.md": "# Quince", "Library/Mail/a.md": "a", "code/other/b.md": "b" };

test("nothing walks the home folder, which would open each folder that macOS guards", () => inHome({ "Documents/a.md": "a", "work/b.md": "b" }, (home, listed) => {
  assert.deepEqual(openDisk({ root: home }).files(), []);
  assert.deepEqual(["~/", "~/**/*.md", "~/*/*.md", "~/Documents/", "~/Documents/*.md"].flatMap(sizesIn(home)).filter(Boolean), []);
  assert.deepEqual([...listed], []);
  assert.equal(sizesIn(home)("~/work").length, 1);
}));

test("a link of the repository leads nowhere outside it, and links that go round end", () => inHome({ ...PRIVATE, "code/work/plan.md": "Build the page.", "code/work/docs/a.md": "a", "code/work/.claude/skills/ours/SKILL.md": "ours" }, (home, listed) => {
  const work = join(home, "code/work");
  symlinkSync("../../..", join(work, ".claude/up"));
  symlinkSync("../../../Documents", join(work, ".claude/letters"));
  symlinkSync("../../..", join(work, "docs/up"));
  symlinkSync("../../../Documents", join(work, "docs/letters"));
  for (let i = 0; i < 20; i++) for (const folder of [".claude", "docs"]) symlinkSync(".", join(work, folder, `a${i}`));
  assert.deepEqual([...openDisk({ root: work }).crew().skill.keys()], ["ours"]);
  assert.deepEqual(sizesIn(work)("docs/").map((f) => f.path), [join(work, "docs/a.md")]);
  assert.equal(sizesIn(work)("docs/**/*.md").length, 1);
  assert.deepEqual([...listed].filter((p) => !p.startsWith("~/code/work") && !p.startsWith("~/.claude")), []);
}));

test("a folder that macOS guards is not listed for being named, and is when the work lies there", () => inHome({ ...PRIVATE, "code/work/plan.md": "The notes are kept in `~/Documents/`, and the 7 files of `~/Documents/`. One is `~/Documents/dairy.md`." }, (home, listed) => {
  const { intake, page } = take({ paths: [join(home, "code/work/plan.md")], root: join(home, "code/work") });
  assert.ok(!listed.has("~/Documents"));
  assert.deepEqual(intake.claims, []);
  assert.deepEqual(intake.names.filter((n) => n.kind === "path").map((n) => n.found), [true, false]);   // that the second is not there is known by asking for its name alone
  assert.ok(!page.includes("diary"));
  assert.match(page, /Folders outside the work, which are not listed for being named: ~\/Documents/);
  assert.equal(openDisk({ root: join(home, "Documents/skills") }).look(join(home, "Documents/skills")).names().length, 1);
}));

test("the ground is the folder that holds .git, whatever the repository's settings call its top", () => inHome({ ...PRIVATE, "code/work/plan.md": "Build it.", "code/work/old.md": "old" }, (home) => {
  const work = join(home, "code/work"), git = (...args) => execFileSync("git", ["-C", work, "-c", "user.name=a", "-c", "user.email=a@b", ...args], { stdio: "ignore" });
  git("init"); git("add", "."); git("commit", "-m", "one"); git("rm", "old.md"); git("commit", "-m", "two");
  const plain = openDisk({ root: work });
  assert.deepEqual([plain.top, plain.lost("old.md").path, plain.hasPast()], [work, "old.md", true]);
  git("config", "core.worktree", "../../../Documents");
  const turned = openDisk({ root: work });
  assert.deepEqual([turned.top, turned.files().sort(), turned.hasPast()], [work, ["plan.md"], false]);
  assert.equal(turned.look(join(home, "Documents/diary.md")).read(), null);
}));

test("the other names that secrets go by", () => {
  const work = scratch("board"), names = [".git-credentials", ".credentials.json", ".npmrc", "hosts.yml", "auth.json", "secrets.yaml", "recovery-codes.txt", "state.tfstate", ".secrets", "client_secret_1.json", "upload.jks", "passwords.csv"];
  put(work, Object.fromEntries([...names, "SecretView.swift", "authors.json"].map((n) => [n, "quince"])));
  const disk = openDisk({ root: work });
  assert.deepEqual(names.filter((n) => disk.look(join(work, n)).read() !== null), []);
  assert.equal(disk.look(join(work, "SecretView.swift")).read(), "quince");
  assert.equal(disk.look(join(work, "authors.json")).read(), "quince");
});

test("a line of letters without an end is read in a moment", () => {
  const work = scratch("board"), from = Date.now();
  put(work, { "plan.md": `Build \`a.js\`.\n\n![](data:image/png;base64,${"iVBORw0KGgo/".repeat(40000)})\n\n${"a".repeat(300000)}` });
  take({ paths: [join(work, "plan.md")], root: work });
  assert.ok(Date.now() - from < 5000);
});

test("what counts as an order to read a file", () => {
  const sent = (sentence) => sendsTo(sentence, "~/a/b.md");
  for (const yes of ["Read `~/a/b.md` first.", "Please read `x.md`, `y.md` and `~/a/b.md` in full.", "Before you start, read `~/a/b.md`.", "Open `~/a/b.md` and go through it.", "**Read `~/a/b.md` whole.**", "Build it, then follow `~/a/b.md`.", "Start with the page `~/a/b.md`.", "First: read [the rules](~/a/b.md)."]) assert.ok(sent(yes), yes);
  for (const no of [
    "Do not read `~/a/b.md`.", "Never open `~/a/b.md`.", "A read-only copy lies in `~/a/b.md`.", "Three questions are still open in `~/a/b.md`.", "The follow-up is kept in `~/a/b.md`.",
    "The owner's own `~/a/b.md` is never read or written.", "He read it out from `~/a/b.md`.", "Read `x.md`, which replaces `~/a/b.md`.", "Read `x.md` and leave `~/a/b.md` alone.", "Read `x.md`, not `~/a/b.md`.", "Read `x.md` and write `~/a/b.md`.", "Don't read `~/a/b.md`.",
  ]) assert.ok(!sent(no), no);
  assert.deepEqual(["Read first", "1. Start here", "Reading list", "State at the start", "What nobody may read", "Do not read"].map(headSends), [true, true, false, false, false, false]);
});

test("a plain list of paths hands them over when it is the whole page, and not under a heading of a plan", () => inHome({ ...PRIVATE, ".ssh/config": "Host quince", "code/work/plan.md": "Build it.\n\n## Leave these alone\n\n- `~/Documents/diary.md`\n- `~/.ssh/config`\n- `~/Documents/`\n\n../..\n", "code/work/list.md": "- ~/code/other/b.md\n- plan.md\n" }, (home, listed) => {
  const work = join(home, "code/work"), read = (name) => take({ paths: [join(work, name)], root: work }).intake.sources.map((s) => s.path.replace(home, "~"));
  assert.deepEqual(read("plan.md"), ["~/code/work/plan.md"]);
  assert.deepEqual(read("list.md").sort(), ["~/code/other/b.md", "~/code/work/list.md", "~/code/work/plan.md"]);
  assert.deepEqual([...listed].filter((p) => !p.startsWith("~/code/work") && p !== "~/code/other"), []);
}));

test("outside the work a folder is not listed for a name, a star or a link", () => inHome({ ...PRIVATE, ".ssh/prod.conf": "a", "code/work/plan.md": "The key is in `~/.ssh/`, and `~/.ssh/prdo.conf`, `~/*.md` and `../other/c.md` say how.", "code/work/docs/a.md": "a" }, (home, listed) => {
  const work = join(home, "code/work");
  symlinkSync("../../../.ssh", join(work, "docs/keys"));
  symlinkSync("../../other", join(work, "docs/other"));
  const { page } = take({ paths: [join(work, "plan.md")], root: work });
  assert.ok(!page.includes("prod.conf"));
  assert.deepEqual(["docs/", "docs/**/*.md", "~/*", "docs/*/*"].map((p) => sizesIn(work)(p).length), [1, 1, 0, 0]);
  assert.deepEqual([...listed].filter((p) => !p.startsWith("~/code/work")), []);
  assert.equal(sizesIn(work)("~/code/other").length, 1);   // a drawing may name another folder outright
  assert.equal(sizesIn(work)("~/Documents/"), false);
}));

test("a skill that is a link is installed by each of its names, wherever it leads, and the other files of the folder do not hide it", () => inHome({ ...PRIVATE, "code/work/a.js": "a", "code/kit/one/SKILL.md": "one", ".claude/skills/a-large-one/SKILL.md": "l" }, (home, listed) => {
  for (let i = 0; i < 30; i++) put(join(home, ".claude/skills/a-large-one"), { [`data/${i}.json`]: "{}" });
  symlinkSync("../../code/kit/one", join(home, ".claude/skills/one"));
  symlinkSync("../../code/kit/one", join(home, ".claude/skills/uno"));
  symlinkSync("../../Documents/skills/quince", join(home, ".claude/skills/quince"));
  assert.deepEqual([...openDisk({ root: join(home, "code/work") }).crew().skill.keys()].sort(), ["a-large-one", "one", "quince", "uno"]);
  assert.ok(![...listed].some((p) => p.startsWith("~/Documents")));
  assert.deepEqual([...walk(join(home, ".claude"), { most: 2, wanted: (name) => name.endsWith(".md") })].length, 1);   // what is not wanted is not counted
}));

test("git is not asked about a repository whose settings or whose .git send it elsewhere, and is about a worktree", () => inHome({ ...PRIVATE, "code/work/plan.md": "Build it." }, (home) => {
  const work = join(home, "code/work"), git = (...args) => execFileSync("git", ["-C", work, "-c", "user.name=a", "-c", "user.email=a@b", ...args], { stdio: "ignore" }), asks = (root) => openDisk({ root }).hasPast();
  git("init"); git("add", "."); git("commit", "-m", "one"); git("worktree", "add", "../tree");
  assert.deepEqual([asks(work), asks(join(home, "code/tree"))], [true, true]);
  put(home, { "code/fake/.git": `gitdir: ${join(work, ".git")}` });
  assert.equal(asks(join(home, "code/fake")), false);
  for (const name of ["include.path", "core.excludesFile"]) {
    git("config", name, "~/Documents/diary.md");
    assert.equal(asks(work), false);
    git("config", "--unset", name);
  }
}));

test("what was not looked through is said", () => inHome({ ...PRIVATE, "code/work/plan.md": "Call `renderBranch` in `closed/`.", "code/work/Credentials.swift": "func renderBranch() {}", "code/work/closed/a.md": "a" }, (home) => {
  const work = join(home, "code/work"), at = (root) => take({ paths: [join(work, "plan.md")], root });
  assert.match(at(work).page, /## Not looked through\n\n- No word was looked for in a file whose name is one that secrets go by: Credentials\.swift\./);
  assert.match(at(home).page, /- The folder of this work is the home folder or holds it/);
  chmodSync(join(work, "closed"), 0);
  const { intake } = at(work);
  chmodSync(join(work, "closed"), 0o700);
  assert.deepEqual(intake.refused, [join(work, "closed")]);
}));

test("a stray % in a link leaves the rest of the page", () => {
  const work = scratch("board");
  put(work, { "plan.md": "See [it](a%zz.md).\n\n- Write `b.js`." });
  assert.equal(take({ paths: [join(work, "plan.md")], root: work }).intake.items.length, 1);
});
