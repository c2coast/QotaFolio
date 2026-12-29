// The walls of each provider's folder, derived from the folders of providers/, so a new provider is a new folder
// and nobody edits a list for it. walls.mjs puts them among the other walls.
import { readdirSync } from "node:fs";

// Each provider folder is the module <Name>Provider, which the code that reads every provider may import.
const folders = readdirSync(new URL("../providers/", import.meta.url), { withFileTypes: true })
  .filter((entry) => entry.isDirectory())
  .map(({ name }) => name);
export const providers = folders.map((name) => `${name[0].toUpperCase()}${name.slice(1)}Provider`);

// A provider's sign-in flow is not pure: it opens the provider's own page and trades what comes back for tokens,
// through the browser and the transport it is handed, and hands the tokens to the vault. So it compiles into
// the app's framework, with a wall of its own in each provider's folder.
export const signins = folders.flatMap((name) => [
  {
    folder: `providers/${name}/signin/`,
    imports: ["CryptoKit", "Foundation", "Kit", "Network", "QotaFolioModel"],
    importFix: "A sign-in flow opens the provider's page through the browser it is handed, hears the answer, and trades it for tokens over the transport it is handed, at the addresses its provider.json names in Kit's catalog. What reaches the Mac is in app/signin/system/.",
    calls: [
      { call: "URLSession", pattern: /\bURLSession\w*/g, fix: "A sign-in flow sends through the transport it is handed. app/collector/system/ holds the URLSession transport." },
      { call: "Date()", pattern: /\bDate\s*\(\s*\)|\bDate\.now\b/g, fix: "A sign-in flow takes now as it is handed, so the app has one clock." },
      { call: "the Keychain", pattern: /\bSecItem\w+|\bSecKeychain\w*|\bkSec\w+/g, fix: "A sign-in flow returns its tokens. The vault in app/vault/ keeps them." },
      { call: "the preferences", pattern: /\bUserDefaults\b|\bCFPreferences\w*/g, fix: "A sign-in flow reads no setting. What it needs comes in the environment it is handed." },
      { call: "the store", pattern: /\bRecorder\b|\bsqlite3?_\w+|\bDatabase(Pool|Queue)\b/g, fix: "A sign-in flow keeps nothing. The vault keeps the sign-in, and the Recorder keeps what the app reads." },
    ],
  },
  {
    folder: `providers/${name}/signin/tests/`,
    imports: ["Foundation", "QotaFolioKit", "QotaFolioModel", "Testing"],
    importFix: "A sign-in flow's tests run its pure pieces on answers written by hand, and need nothing else.",
    calls: [
      { call: "URLSession", pattern: /\bURLSession\w*/g, fix: "A test of a sign-in flow reaches no server. Hand the piece the answer." },
    ],
  },
]);
