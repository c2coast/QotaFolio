// tools/new provider <name> --like <provider>: a new provider's folder, for an agent to fill in. It writes what
// every provider holds, and a copy of the sign-in of the provider named by --like, because a sign-in flow is
// hundreds of lines and a new provider signs in as one that exists does. Every value it cannot know is a FILL,
// which make check names, so the check is red until each is written. It never edits a file outside the folder.
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { generated } from "./gen.mjs";
import { FILL, providers, RESERVED, STEPS } from "./gen-providers.mjs";

const root = new URL("../", import.meta.url);
const read = (path) => readFileSync(new URL(path, root), "utf8");
const typeOf = (folder) => folder[0].toUpperCase() + folder.slice(1);

function refuse(message) {
  process.stderr.write(`tools/new: ${message}\n`);
  process.exit(2);
}

function usage(all) {
  const kinds = all.map((p) => `    --like ${p.folder.padEnd(8)} ${p.signIn.steps}: ${STEPS[p.signIn.steps]}`);
  return [
    "usage: tools/new provider <name> --like <provider>",
    "",
    "  <name>  the new provider's folder and id: lower-case letters and digits, such as acme.",
    "  --like  the provider whose sign-in is like the new one's. tools/new copies that sign-in:",
    ...kinds,
    "",
  ].join("\n");
}

// Every name the build already holds: each type the Swift declares, each module it imports, and each target. A
// generated file is left out: it is made of the folders, and names a provider only while its folder is there.
function namesTaken() {
  const made = new Set(generated.map(({ path }) => path));
  const swift = execFileSync("git", ["ls-files", "-z", "--cached", "--others", "--exclude-standard", "*.swift"], { cwd: root })
    .toString().split("\0").filter((p) => p && !made.has(p) && existsSync(new URL(p, root)));
  const taken = new Map();
  for (const path of swift) {
    const text = read(path);
    for (const [, name] of text.matchAll(/\b(?:class|struct|enum|actor|protocol|typealias)\s+([A-Za-z_]\w*)/g)) taken.set(name, path);
    for (const [, name] of text.matchAll(/^\s*(?:@\w+\s+)*import\s+(?:(?:struct|class|enum|protocol|func|var|let|typealias)\s+)?(\w+)/gm)) {
      taken.set(name, `the module ${name}`);
    }
  }
  for (const [, name] of read("project.yml").matchAll(/^ {2}([A-Za-z]\w*):\s*$/gm)) taken.set(name, `the target ${name} of project.yml`);
  return taken;
}

// The sign-in of `like`, as the new provider's: every type it declares at the top of a file, and every file,
// takes the new provider's name in place of the provider's word that starts it, or before it, so no name is
// declared twice in the one framework every sign-in compiles into. Its tests stay behind: they test the
// other provider's values. The string values of its Wire, what it sends that is not an address, are FILLs.
function copiedSignIn(like, id, Type) {
  const from = `providers/${like.folder}/signin/`;
  const words = [like.type, like.id].map((w) => w.toLowerCase());
  const renamed = (name) => {
    const word = words.find((w) => name.toLowerCase().startsWith(w) && name.length > w.length);
    return Type + (word ? name.slice(word.length) : name);
  };
  const sources = readdirSync(new URL(from, root)).filter((f) => f.endsWith(".swift")).sort();
  const texts = sources.map((file) => read(from + file));
  const declared = new Map();
  for (const text of texts) {
    const top = /^(?:(?:public|internal|private|fileprivate|nonisolated|final|indirect)\s+)*(?:class|struct|enum|actor|protocol|typealias)\s+(\w+)/gm;
    for (const [, name] of text.matchAll(top)) declared.set(name, renamed(name));
  }
  const member = new RegExp(`(?<=\\W|Provider)\\.${like.id}\\b(?![.\\w-])`, "g");
  const wire = /^(\s*static let (\w+)(?:: String)? = )"((?:[^"\\]|\\.)*)"\s*$/gm;
  const files = sources.map((file, i) => {
    let text = texts[i].replace(/\b[A-Za-z_]\w*\b/g, (word) => declared.get(word) ?? word).replace(member, `.${id}`);
    if (/\benum \w+Wire\b/.test(text)) {
      text = text.replace(wire, (_, head, name, value) => `${head}"${FILL} write ${Type}'s ${name}. ${like.type}'s is ${value}."`);
    }
    const stem = file.slice(0, -".swift".length);
    return { path: `signin/${declared.get(stem) ?? renamed(stem)}.swift`, text };
  });
  return { files, declared: [...declared.values()] };
}

function providerJSON(like, id, Type) {
  const addresses = Object.fromEntries(like.addresses.map(({ name, method, host, path }) => [
    name, `${FILL} write GET or POST, a space, and the https address of ${Type}'s that its sign-in calls ${name}. ${like.type}'s is ${method} https://${host}${path}.`,
  ]));
  const signIn = {
    steps: like.signIn.steps,
    expiry: `${FILL} write always, when every grant says when its access token runs out, or sometimes.`,
    ...(like.signIn.refreshAfter === null ? {} : {
      refreshAfter: `${FILL} write the whole seconds after which a sign-in is refreshed, whatever its access token says, or remove the line when expiry is always.`,
    }),
    envelope: { expiry: like.signIn.expiryKey, ...(like.signIn.accountKey ? { account: like.signIn.accountKey } : {}) },
  };
  return JSON.stringify({
    id,
    name: `${FILL} write the provider's name, as the app says it, such as Anthropic.`,
    product: `${FILL} write the product, as qota status says it, such as Claude.`,
    mark: `ProviderMark${Type}`,
    pace: `${FILL} write an object of fresh, openedThisQuarterHour and openedThisHour, each a whole number of seconds, as providers/${like.folder}/provider.json has them.`,
    addresses,
    signIn,
  }, null, 2) + "\n";
}

const request = (Type) => `import Kit

extension ${Type} {
    /// ${FILL} say what the usage request is: its method and address, and what each header is for.
    public static let usage = UsageRequest(
        host: "${FILL} write the host of ${Type}'s usage address, such as api.${Type.toLowerCase()}.example.",
        path: "${FILL} write the path of the usage address, such as /usage.",
        headers: [
            .init("Accept", "application/json"),
        ],
        mostBytes: 256 * 1024
    )
}
`;

const parse = (Type) => `import Foundation
import Kit

/// ${FILL} say what ${Type}'s answer to its usage address is: where its limits are, and what of it is not read.
public enum ${Type} {
    /// The reading of one answer, true at the moment the caller names, each limit in the order sent.
    public static func parse(_ answer: Data, of account: AccountID, at moment: Date) throws(ParseFailure) -> SentReading {
        // ${FILL} read the answer into a SentReading, by the three rules of a parser. Until then every answer fails with its bytes, and the store keeps it.
        // Kit's Wire.number, Wire.text and Wire.readable read a number, a word and a kind word of the answer as every parser reads them.
        throw ParseFailure(answer, "the parser is not written yet")
    }
}
`;

// The mark's catalog, as the other provider's is made: its Contents.json, and an image for each look whose drawing
// is a FILL, because the mark is the new provider's own.
function markCatalog(like, Type) {
  const from = `providers/${like.folder}/mark.xcassets/`;
  const set = `${from}${like.mark}.imageset/`;
  const mark = `ProviderMark${Type}`;
  const looks = readdirSync(new URL(set, root)).filter((f) => f.endsWith(".svg")).sort();
  return [
    { path: "mark.xcassets/Contents.json", text: read(`${from}Contents.json`) },
    { path: `mark.xcassets/${mark}.imageset/Contents.json`, text: read(`${set}Contents.json`).replaceAll(like.mark, mark) },
    ...looks.map((file) => {
      const word = file.slice(like.mark.length + 1, -".svg".length);
      const look = `${word.replace("-high", "")} look${word.endsWith("-high") ? " with Increase Contrast" : ""}`;
      const box = read(set + file).match(/viewBox="([^"]*)"/)?.[1] ?? "0 0 26 26";
      return {
        path: `mark.xcassets/${mark}.imageset/${file.replace(like.mark, mark)}`,
        text: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${box}"><!-- ${FILL} draw ${Type}'s mark for the ${look}, in the viewBox ${box}, as ${set}${file} is drawn. --></svg>\n`,
      };
    }),
  ];
}

const fixture = (Type) => [
  { path: "fixtures/usual.raw.json", text: `${JSON.stringify(`${FILL} replace this file with one answer of ${Type}'s, as tools/capture wrote it, with every number, time and name made up. Rename the pair for the state it shows.`)}\n` },
  {
    path: "fixtures/usual.reading.json",
    text: JSON.stringify({
      why: `${FILL} write what this pair shows, such as the usual answer of an account with a session and a week.`,
      limits: `${FILL} write each limit the raw answer states, worked out by hand: its period, used, resets and severity.`,
    }, null, 2) + "\n",
  },
];

function main(argv) {
  let all;
  try {
    all = providers();
  } catch (error) {
    refuse(`${error.message}\nA provider's folder is not finished. Finish it, or remove it, before you start another.`);
  }
  const [kind, name, ...rest] = argv;
  const like = rest[0] === "--like" && rest.length === 2 ? all.find((p) => p.folder === rest[1]) : undefined;
  if (kind !== "provider" || !name || name.startsWith("-")) refuse(`the one kind of thing tools/new makes is a provider, with its name.\n${usage(all)}`);
  if (!/^[a-z][a-z0-9]*$/.test(name)) {
    refuse(`${name} cannot be a provider's name. The name is its folder and its id: lower-case letters and digits, from a letter, such as acme.`);
  }
  if (RESERVED.has(name)) refuse(`${name} cannot be a provider's name. Swift keeps the word ${name} for itself, and the catalog names each provider by its id.`);
  if (existsSync(new URL(`providers/${name}`, root))) refuse(`providers/${name}/ exists already. Choose another name, or finish the provider that is there.`);
  const twin = all.find((p) => p.id === name);
  if (twin) refuse(`${name} is the id of providers/${twin.folder}/. Each provider has its own id. Choose another name.`);
  if (!like) {
    const said = rest[0] === "--like" && rest[1] ? `${rest[1]} is not a provider's folder. ` : "";
    refuse(`${said}Say which provider's sign-in the new one's is like.\n${usage(all)}`);
  }

  const Type = typeOf(name);
  const signIn = copiedSignIn(like, name, Type);
  const taken = namesTaken();
  const clash = [Type, `${Type}Provider`, ...signIn.declared].find((n) => taken.has(n));
  if (clash) refuse(`${name} cannot be a provider's name. Its folder would declare ${clash}, which is ${taken.get(clash)} already. Choose another name.`);

  const files = [
    { path: "provider.json", text: providerJSON(like, name, Type) },
    { path: "request.swift", text: request(Type) },
    { path: "parse.swift", text: parse(Type) },
    ...fixture(Type),
    ...markCatalog(like, Type),
    ...signIn.files,
  ];
  for (const { path, text } of files) {
    const at = new URL(`providers/${name}/${path}`, root);
    mkdirSync(new URL(".", at), { recursive: true });
    writeFileSync(at, text);
  }
  console.log(`Wrote providers/${name}/, with ${like.type}'s sign-in made ${Type}'s:`);
  for (const { path } of files) console.log(`  providers/${name}/${path}`);
  console.log(`Run make check next. Each red line names a file, a line and what to write there.`);
  console.log(`The whole procedure is .claude/skills/add-provider/SKILL.md.`);
}

if (import.meta.main) main(process.argv.slice(2));
