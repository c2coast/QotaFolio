// The update-signing key asks the owner once for each version of Sparkle, and never at a release that follows. The
// key's access list trusts Sparkle's generate_appcast by its code hash, so the lane runs only a copy with Sparkle's
// own bytes, wherever it lies, and `ship.sh health` reads the access list to say beforehand whether the signing step
// will ask. The rule runs the lane on the scratch tree of release-lane.mjs, with a stand-in tool, and reads access
// lists written in the shape `security dump-keychain -a` prints. It reads no Keychain and runs no tool of Sparkle's.
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { chmodSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { execFileSync, spawnSync } from "node:child_process";
import { test } from "node:test";
import { git, scratch } from "./release-lane.mjs";
import { lineAt, read, report } from "./tree.mjs";

const pins = read("tools/release/sparkle.sh");
const pin = pins.match(/^SPARKLE_VERSION=(\S+)$/m);
const pinned = pin?.[1];
const built = read("project.yml").match(/^\s*Sparkle: \{.*exactVersion: ([\d.]+) \}/m)?.[1];
report("the Sparkle whose generate_appcast the lane pins is the one project.yml builds", 1,
  pinned === built ? [] : [
    `tools/release/sparkle.sh:${pin ? lineAt(pins, pin.index) : 1} pins Sparkle ${pinned}, and project.yml builds ${built}. Pin ${built}'s own bytes: download its Sparkle-for-Swift-Package-Manager.zip, check its SHA-256 against the checksum in Sparkle's Package.swift at that tag, and write the SHA-256 of bin/generate_appcast.`,
  ]);

test("the lane runs no generate_appcast whose bytes are not Sparkle's own, and runs one that is", () => {
  const { lane, tree, out, dir } = scratch();
  assert.match(lane("appcast").stderr, /FAIL: Sparkle's generate_appcast is not on disk/);

  const bin = join(out, "DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin");
  mkdirSync(bin, { recursive: true });
  const tool = join(bin, "generate_appcast");
  writeFileSync(tool, `#!/bin/bash\ntouch "${dir}/ran"\n`);
  chmodSync(tool, 0o755);
  const refused = lane("appcast");
  assert.equal(refused.status, 1);
  assert.match(refused.stderr, /FAIL: no generate_appcast on this Mac has Sparkle 2\.9\.4's own bytes, so the lane runs none/);
  assert.equal(existsSync(join(dir, "ran")), false);

  const lanes = join(tree, "tools/release/sparkle.sh");
  const own = createHash("sha256").update(readFileSync(tool)).digest("hex");
  writeFileSync(lanes, readFileSync(lanes, "utf8").replace(/^GENERATE_APPCAST_SHA256=\w+$/m, `GENERATE_APPCAST_SHA256=${own}`));
  lane("appcast");
  assert.equal(existsSync(join(dir, "ran")), true);
});

test("the preflight refuses, before the archive, a Sparkle that project.yml builds and the lane does not pin", () => {
  const { lane, tree } = scratch();
  const yml = join(tree, "project.yml");
  writeFileSync(yml, readFileSync(yml, "utf8").replace(/exactVersion: [\d.]+/, "exactVersion: 9.9.9"));
  git(tree, "commit", "-qam", "Sparkle 9.9.9");
  const r = lane("preflight");
  assert.equal(r.status, 1);
  assert.match(r.stderr, new RegExp(`FAIL: project\\.yml builds Sparkle 9\\.9\\.9, and tools/release/sparkle\\.sh pins the generate_appcast of Sparkle ${pinned.replaceAll(".", "\\.")}\\. Pin the new version's own bytes`));
});

// One item of a dump, in the shape print_access in Apple's SecurityTool/macOS/keychain_utilities.c prints: its
// attributes, then its access list, one entry for each authorization, as the login Keychain prints the Sparkle key.
// `decrypt` holds the code hashes its programs are trusted by, and `partitions` the item's partition list, which an
// item made before macOS 10.12 lacks. The tool prints a partition list it cannot decode as "invalid partition ID".
const APPCAST = "58c200db81364dcee1f17f4cf09b6328279bad30";
// generate_keys, which made the key.
const MAKER = "aa5796a8eb378a3ad0d4749e89c8b1fe32e2a9cc";
function item({ service = "https://sparkle-project.org", account = "net.c2coast.QotaFolio", decrypt = [], partitions, invalid = false, cut = false, merged = false }) {
  const apps = decrypt.flatMap((hash, i) => [`            ${i}: /tmp/gone/bin/tool (status -67068)`, `                requirement: cdhash H"${hash}"`]);
  // print_access prints only the authorizations of an entry whose contents it could not read.
  const entry = (n, auths, description, applications, whole = true) => [
    `    entry ${n}:`,
    `        authorizations (${auths.length}): ${auths.join(" ")}`,
    ...(whole ? ["        don't-require-password", `        description: ${description}`, ...applications] : []),
  ];
  return [
    'keychain: "/tmp/scratch.keychain-db"',
    "version: 512",
    'class: "genp"',
    "attributes:",
    `    "acct"<blob>="${account}"`,
    `    "svce"<blob>="${service}"`,
    `access: ${partitions ? 5 : 4} entries`,
    ...entry(0, ["decrypt", "derive", "export_clear", "export_wrapped", "mac", ...(merged ? ["partition_id"] : []), "sign"], "Private key for signing Sparkle updates", [`        applications (${decrypt.length}):`, ...apps]),
    ...entry(1, ["encrypt"], "Private key for signing Sparkle updates", ["        applications: <null>"]),
    ...entry(2, ["integrity"], "abc123", ["        applications: <null>"]),
    ...(partitions ? entry(3, ["partition_id"], invalid ? `invalid partition ID: ${partitions.join("")}` : partitions.join(", "), ["        applications: <null>"], !cut) : []),
    ...entry(4, ["change_acl"], "Private key for signing Sparkle updates", ["        applications (0):"]),
  ].join("\n");
}

test("health says the signing step asks unless the key trusts generate_appcast's code hash, wherever the tool lies, and says when the dump does not tell", () => {
  const { tree } = scratch();
  const judge = (...items) => judgeBy(APPCAST, ...items);
  const judgeBy = (hash, ...items) =>
    ({ 0: "trusted", 1: "asks", 2: "cannot tell" })[
      spawnSync("bash", ["-c", `fail() { exit 9; }; . "$1" && signing_trusted "$2" net.c2coast.QotaFolio`, "_", join(tree, "tools/release/sparkle.sh"), hash], {
        input: items.join("\n") + "\n",
        encoding: "utf8",
      }).status
    ];

  // The key as it was at 1.15.0: generate_keys made it, and only generate_keys reads it without asking.
  assert.equal(judge(item({ decrypt: [MAKER], partitions: [`cdhash:${MAKER}`] })), "asks");
  // After Always Allow: both lists hold generate_appcast's hash, and the path it was added from is long gone.
  assert.equal(judge(item({ decrypt: [MAKER, APPCAST], partitions: [`cdhash:${MAKER}`, `cdhash:${APPCAST}`] })), "trusted");
  // The access list trusts the tool and the partition list does not: macOS still asks.
  assert.equal(judge(item({ decrypt: [MAKER, APPCAST], partitions: [`cdhash:${MAKER}`] })), "asks");
  // The partition list trusts the tool and the access list does not: macOS still asks.
  assert.equal(judge(item({ decrypt: [MAKER], partitions: [`cdhash:${MAKER}`, `cdhash:${APPCAST}`] })), "asks");
  // An item with no partition list answers by its access list alone.
  assert.equal(judge(item({ decrypt: [APPCAST] })), "trusted");
  // Another item that trusts the tool says nothing of the key.
  assert.equal(judge(item({ account: "elsewhere", decrypt: [APPCAST], partitions: [`cdhash:${APPCAST}`] }), item({ decrypt: [MAKER], partitions: [`cdhash:${MAKER}`] })), "asks");
  assert.equal(judge(item({ decrypt: [MAKER], partitions: [`cdhash:${MAKER}`] }), item({ service: "elsewhere", decrypt: [APPCAST] })), "asks");

  // What the dump does not say is never "will not ask".
  assert.equal(judge(), "cannot tell");
  assert.equal(judge(item({ account: "elsewhere", decrypt: [APPCAST] })), "cannot tell");
  assert.equal(judge(item({ decrypt: [APPCAST], partitions: [`cdhash:${APPCAST}`] }), item({ decrypt: [MAKER], partitions: [`cdhash:${MAKER}`] })), "cannot tell");
  assert.equal(judge(item({ decrypt: [APPCAST], partitions: [`cdhash:${APPCAST}`], invalid: true })), "cannot tell");
  assert.equal(judgeBy("", item({ decrypt: [APPCAST], partitions: [`cdhash:${APPCAST}`] })), "cannot tell");
  assert.equal(judge(item({ decrypt: [APPCAST], partitions: [`cdhash:${MAKER}`], cut: true })), "cannot tell");
  assert.equal(judge(item({ decrypt: [APPCAST], merged: true })), "cannot tell");
});

test("health and the preflight say the verdict in words, before the archive, and the dump reaches neither", () => {
  const { lane, tree, dir } = scratch();
  const bin = join(dir, "Library/Developer/Xcode/DerivedData/x/SourcePackages/artifacts/sparkle/Sparkle/bin");
  mkdirSync(bin, { recursive: true });
  writeFileSync(join(bin, "generate_appcast"), "stand-in\n");
  const lanes = join(tree, "tools/release/sparkle.sh");
  const own = createHash("sha256").update("stand-in\n").digest("hex");
  writeFileSync(lanes, readFileSync(lanes, "utf8").replace(/^GENERATE_APPCAST_SHA256=\w+$/m, `GENERATE_APPCAST_SHA256=${own}`));
  mkdirSync(join(tree, "Sources"));
  execFileSync("/usr/libexec/PlistBuddy", ["-c", "Add :SUPublicEDKey string KEY", join(tree, "Sources/Info.plist")]);
  git(tree, "add", "-A");
  git(tree, "commit", "-qm", "the stand-in's pin and the app's key");
  writeFileSync(join(dir, "cdhash"), APPCAST);
  const secret = "canary-of-another-item";
  const runs = (key) => {
    writeFileSync(join(dir, "dump"), [item({ account: secret, decrypt: [APPCAST] }), key].join("\n") + "\n");
    const health = lane("health");
    const preflight = lane("preflight");
    for (const r of [health, preflight]) assert.equal((r.stdout + r.stderr).includes(secret), false);
    return { signing: health.stdout.match(/^STATUS\|signing\|.*$/m)?.[0], preflight: preflight.stdout, status: preflight.status };
  };

  const trusted = runs(item({ account: "x", decrypt: [APPCAST], partitions: [`cdhash:${APPCAST}`] }));
  assert.match(trusted.signing, /^STATUS\|signing\|ok\|The signing step will not ask/);
  assert.equal(trusted.status, 0);
  assert.doesNotMatch(trusted.preflight, /before the appcast step/);

  const asks = runs(item({ account: "x", decrypt: [MAKER], partitions: [`cdhash:${MAKER}`] }));
  assert.match(asks.signing, /^STATUS\|signing\|warn\|The signing step will ask once\. .*press Always Allow/);
  assert.equal(asks.status, 0);
  assert.match(asks.preflight, /== before the appcast step: The signing step will ask once\./);

  const unread = runs(item({ account: "x", decrypt: [APPCAST], partitions: [`cdhash:${APPCAST}`], invalid: true }));
  assert.match(unread.signing, /^STATUS\|signing\|warn\|The lane could not read the key's access list/);
  assert.match(unread.preflight, /== before the appcast step: The lane could not read/);

  assert.equal(readFileSync(join(dir, "dumps.log"), "utf8").trim().split("\n").length, 6);
});

test("health reads the key's public half from the item's comment, which generate_keys writes, and not from the key", () => {
  const { tree } = scratch();
  const found = 'keychain: "/tmp/scratch.keychain-db"\n    "icmt"<blob>=0x5075 "Public key (SUPublicEDKey value) for this key is:\\012\\012+Uriw9CKPj0Td8jGSIwzbKdfS2vLkL3Wo9TcQanzMLk="\n';
  const r = spawnSync("bash", ["-c", '. "$1" && item_public_key', "_", join(tree, "tools/release/sparkle.sh")], { input: found, encoding: "utf8" });
  assert.equal(r.stdout, "+Uriw9CKPj0Td8jGSIwzbKdfS2vLkL3Wo9TcQanzMLk=\n");
});
