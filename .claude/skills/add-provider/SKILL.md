---
name: add-provider
description: Add a usage provider to QotaFolio, a company whose limits the app shows, by the paved path. tools/new provider writes the folder, make check names each part still to write, and this page is the whole procedure from an empty folder to make check and make test green and a recording that proves what the card says. Use when you are asked to add a provider, to show the limits of a new AI service, or to change what a provider's folder holds.
---

# Add a provider to QotaFolio

A provider is a company whose limits QotaFolio shows, such as Anthropic for Claude. This page is the whole procedure to add one. Follow it from the top. You need no other page of this repository.

## The rule

A provider is one folder, `providers/<name>/`, with fixed names.

- You add the folder. You never edit a list of providers. `tools/gen` writes every list from the folders.
- The check, `make check`, names each mistake as `file:line` and then what to do. The landing check runs the same rules.
- The code in the folder describes and reads. The app sends the requests, keeps the sign-ins and stores the readings.

The folder is the whole provider, its mark included. The one thing outside it is the proof of what a person sees, a recording in `recordings/usage/` (step 11).

The app asks a provider with a sign-in that the person made in QotaFolio, through the provider's own page. QotaFolio never reads another program's stored login. If the provider has no sign-in for other apps, or no address that answers with the account's usage, it cannot be a QotaFolio provider. Stop, and say so in your report.

Before you start, run `make check` on a clean tree. Its last line must start with `check: pass`. If it fails, the failure is not yours. Report it in one line.

## Step 1. Make the folder

Find out how a person signs in to the provider. Then pick the provider that exists and signs in the same way:

| A person signs in | Pick |
|---|---|
| In the browser: the provider's page asks them to approve, and sends the browser back to the app | `--like claude` |
| With a device code: the app shows a code, and the person types it on the provider's page | `--like codex` |

Run `tools/new` with the new provider's name and your pick:

```
tools/new provider acme --like codex
```

The name is the folder's name and the provider's id. It is lower-case letters and digits, from a letter. `tools/new` refuses a name that a provider has, a word that Swift keeps, and a name whose types the build declares already. It also refuses to start a provider while another provider's folder is not finished: finish that folder, or remove it, first. Each refusal says why, such as:

```
tools/new: providers/claude/ exists already. Choose another name, or finish the provider that is there.
tools/new: network cannot be a provider's name. Its folder would declare Network, which is the module Network already. Choose another name.
```

`tools/new` writes this folder, and no file outside it:

```
providers/acme/
  provider.json        what the provider is, as data
  request.swift        the usage request, as data
  parse.swift          the parser: the provider's answer in, a reading out
  fixtures/            each answer beside the reading it must give
    usual.raw.json
    usual.reading.json
  signin/              the sign-in of codex, with every type and file renamed for acme
  mark.xcassets/       the provider's mark: an asset catalog with one imageset, which the app merges into its own catalog
    ProviderMarkAcme.imageset/
```

## Step 2. Read what the check says

```
make check
```

The check is red, and that is right. It takes about a second. Most of its lines are of two kinds:

- `is not filled in:` A `FILL:` marks a value that `tools/new` cannot know, and the line says what to write. Replace the whole string or comment that holds the `FILL:`.
- `names OpenAI, which is providers/codex/.` The sign-in is a copy, and that line still holds a word or a value of the provider you copied. Write the new provider's own, or remove what the new provider does not need.

Work through steps 3 to 10. Run `make check` as often as you like. The lines that a new provider meets are in "When the check says no", each with what to do.

## Step 3. Say what the provider is

`provider.json` holds these fields, and no others:

| Field | What it is |
|---|---|
| `id` | What the store and the Keychain call the provider. `tools/new` writes the name. Do not change it: it never changes once a store holds it, and the copied sign-in names it. |
| `name` | The provider's name, as the app says it: "Anthropic". |
| `product` | The product, as `qota status` says it: "Claude". |
| `mark` | The name of the mark's image in the folder's `mark.xcassets`. `tools/new` writes `ProviderMark<Name>`. No other provider's mark has the name. |
| `pace` | `fresh`, `openedThisQuarterHour` and `openedThisHour`: how many seconds a reading stays fresh, and how often the app asks while the panel was opened in the last quarter hour and in the last hour. Each is a whole number, 60 or more. Ask no faster than the provider allows. |
| `addresses` | Each address the sign-in sends to, by its name, as `"token": "POST https://auth.acme.example/oauth/token"`. The method is GET or POST. The address is https, with a path, and with no port, query or fragment. The usage address is not here: it is `request.swift`. |
| `signIn` | How the sign-in is kept: `steps`, `expiry`, `refreshAfter` and `envelope`. |

`signIn` holds:

- `steps`: `browser` or `deviceCode`, the kind of sign-in. `tools/new` writes the kind of the provider you copied. The screens of the add flow draw by it.
- `expiry`: `always` when every grant says when its access token runs out, and `sometimes` when a grant can leave it out.
- `refreshAfter`: the seconds after which the vault refreshes a sign-in, whatever its access token says. A provider whose `expiry` is `sometimes` must have it. Remove the line otherwise.
- `envelope`: the keys under which a Keychain item keeps the access token's expiry, `expiry`, and the provider's own id for the account, `account`. Write `account` only when the grant carries that id, and step 7 says what follows when it does not. A key is a word in camel case, such as `acmeAccountID`. It never changes once a Keychain item holds it.

The names in `addresses` are the names that the copied sign-in reads, as `Kit.Provider.acme.address("token")!`. Keep each name that the sign-in reads, and give it the new provider's address. Remove a name only together with the code that reads it.

## Step 4. Draw the mark

The app draws the provider's mark in the menu bar, on the card and in the add flow. It is the provider's own asset catalog, `mark.xcassets/`, which the build merges into the app's.

`mark.xcassets/ProviderMarkAcme.imageset/` holds `Contents.json` and four SVG images, one for each look: light, dark, and each of them with Increase Contrast. Each image is a `FILL:`. Replace each file with the provider's own mark for its look, in the viewBox that the `FILL:` names, in the shape and colours of the other providers' marks. Keep the file names: `Contents.json` names them.

## Step 5. Write the catalog

When `provider.json` is done, run:

```
tools/gen
```

It writes the five files of the catalog from the folders: `kit/model/Providers.swift`, `app/providers/Catalog.swift`, `app/signin/SignIns.swift`, `Sources/QotaFolioModel/Identity/AccountProvider.swift` and `project-providers.yml`. Never edit them. Commit them with the folder.

Run `tools/gen` again after every change to `provider.json`. When it refuses the file, it prints one line that says why, and writes nothing:

```
tools/gen: providers/acme/provider.json:1 addresses.deviceStart is "https://auth.acme.example/device/code". An address is GET or POST, a space, and https://host/path with no port, query or fragment.
```

## Step 6. Describe the usage request

`request.swift` is the usage request, as data:

```swift
import Kit

extension Acme {
    /// The usage request: `GET https://api.acme.example/v1/usage`, with the account's OAuth token.
    public static let usage = UsageRequest(
        host: "api.acme.example",
        path: "/v1/usage",
        headers: [
            .init("Accept", "application/json"),
            .init("Acme-Account", .signInAccount),
            .init("User-Agent", .app),
        ],
        mostBytes: 256 * 1024
    )
}
```

- The method is `.get` when you leave out `method:`.
- A header's value is made of parts: text, `.app`, the app's name and version as the bundle says them, and `.signInAccount`, the provider's own id for the account, which the sign-in carries. A header with `.signInAccount` needs an `account` key in `signIn.envelope`.
- `mostBytes` is the largest answer the app reads. Make it room for any answer and no more.

You never send the request. The Collector sends it, and adds the access token as `Authorization: Bearer`. A provider never sees a token.

## Step 7. Make the sign-in the provider's

`signin/` is the sign-in of the provider you copied. `<Name>SignIn` is its entry, such as `AcmeSignIn`. The catalog calls it by that name, and it gives:

- `flow(in:)`: a new sign-in flow, for one attempt. It opens the provider's page through the browser it is handed, and trades what comes back for tokens through the transport it is handed.
- `identity(in:)`: whose account a grant is. Claude's asks a profile address. Codex's reads the account from the grant's own token.
- `refresh`: the vault's refresh, the request and the reading of its answer.
- `revoke(in:)`: how a grant ends at the provider. Only a provider whose `provider.json` names a `revoke` address has it.

### What each copy assumes of the provider

A copy is the other provider's whole flow, not a plain one. Compare each step below with the provider's documentation before you edit a line. Remove or rework each step that the provider does not have. The file names are those of a copy for acme.

`--like codex` assumes these steps:

1. A POST to `deviceStart` with the client id answers a user code, a device id and a poll interval. `AcmeDeviceCodeClient.swift` sends it, and `AcmeDeviceFlowDTO.swift` reads the answer.
2. A POST to `devicePoll` waits until the person approves. Its answer is an authorization code and a PKCE verifier, not tokens.
3. A POST to `token` trades that code and verifier for an access token, a refresh token and an ID token. `AcmeDeviceCodeExchange.swift` sends it, and `AcmeTokenDTO.swift` reads the answer.
4. The ID token's claim names the account. `AcmeIDTokenDecoder.swift` reads it, and `AcmeAccountIdentity.swift` and `AcmeIdentityFromToken.swift` make the identity from it.
5. The access token's own `exp` claim says when it runs out, so `expiry` is `sometimes`. The refresh is a form POST, and its answer may leave out the refresh token and the ID token.

When the poll answers the tokens itself, delete `AcmeDeviceCodeExchange.swift`. Then rework the poll's answer in `AcmeDeviceFlowDTO.swift`, the poll in `AcmeDeviceCodeClient.swift`, the token's form in `AcmeTokenDTO.swift`, and `AcmeOAuthAcquirer.swift`, which then returns the poll's tokens.

`--like claude` assumes these steps:

1. The provider's authorize page takes the client id, the scope, a PKCE challenge, a state and a `prompt`. It sends the browser back to `http://localhost:<port>/callback`. `AcmeOAuthAcquirer.swift` builds the page's address.
2. A loopback listener on this Mac hears that return: `AcmeLoopbackListener.swift`, `AcmeLoopbackConnectionReader.swift`, `AcmeLoopbackHTTP.swift` and `AcmeCallbackListening.swift`. The app hears a browser's return in no other way. If the provider allows no localhost return for an app, stop, and say so in your report.
3. A JSON POST to `token` trades the code for an access token, a refresh token and how many seconds the access token lasts, so `expiry` is `always`. `AcmeAuthCodeExchange.swift` sends it, and `AcmeTokenDTO.swift` reads it.
4. A GET to `profile` says whose account the grant is: `AcmeProfileClient.swift` and `AcmeProfileParser.swift`.
5. A POST to `revoke` ends a grant: `AcmeRevokeClient.swift`. Without a revoke address, remove `revoke` from `addresses`, delete the file and `revoke(in:)`.
6. The refresh is a JSON POST, and its answer carries both tokens and the lifetime.

A provider that sends a form where the copy sends JSON, or the reverse, reworks the body of the request in the file that sends it, and the reading of the answer.

### A grant with no account id

When the grant carries no id for the account, leave `account` out of `signIn.envelope`, and send no `.signInAccount` header in `request.swift`. Then `identity(in:)` has two choices:

- When the provider has an address that says whose account a token is, ask it, as `AcmeProfileClient.swift` does in a copy of claude.
- When it has none, the identity throws, as `UsageProviderError.configuration`. The account then has no identity. It polls and shows its numbers as any other account does. But the add flow cannot tell that a second sign-in is the same account, so the same account can be added twice and show the same numbers twice. A reconnect keeps the account's history, because nothing can be compared.

In a copy of codex with no account id, delete `AcmeIDTokenDecoder.swift` and `AcmeAccountIdentity.swift`. Make `AcmeIdentityFromToken.swift` the identity that throws, or replace it with a profile request. Remove the reading of the ID token from `AcmeRefresh.swift` and `AcmeTokenDTO.swift`.

### The types a sign-in is written against

- `ProviderEnvironment`, what every flow is handed, is in `app/signin/Environment.swift`. `ProviderIdentityFetching`, `BrowserOpening`, `MonotonicClock` and `RandomBytesGenerating` are in `app/signin/Dependencies.swift`.
- `OAuthTokenAcquirer`, what a flow is, and `GrantRevoking` are in `Sources/QotaFolioCore/Models/TokenVault.swift`. The phases a flow reports, `AccountFlowPhase`, are in `Sources/QotaFolioCore/Models/AuthFlow.swift`.
- `OAuthTokenSet`, what a flow returns, and `ValidAccessToken`, what an identity is handed, are in `Sources/QotaFolioCore/Models/Credentials.swift`.
- `GrantRefreshing`, `OAuthTokenRefreshDelta`, what a refresh's answer carries, and `TokenRefreshError` are in `Sources/QotaFolioCore/Models/Refresh.swift`.
- `ProviderAccountIdentity`, whose account a grant is, is in `Sources/QotaFolioModel/Identity/AccountIdentity.swift`.

### Make the copy the provider's

The file whose name ends in `Wire` holds what the sign-in sends that is not an address: the client id, the pages it opens, the scope. Each of its text values is a `FILL:`. Write the provider's own, from its documentation for other apps.

Read every line in `signin/` that the check names. Each is a place where the copy still does what the other provider does: a header, a field of an answer, a claim of a token, a word in a log. Make it what the new provider does. Then read the rest of the copy once, with the provider's documentation beside it. A value that names no provider, such as the shape of a request body, does not show in the check.

The rules of a sign-in:

- It imports CryptoKit, Foundation, Kit, Network and `QotaFolioCore` only.
- It makes no `URLSession`, calls no `Date()`, and touches neither the Keychain, the preferences nor the store. It sends through the transport that it is handed, and reads the time from the `now` that it is handed.
- Every sign-in compiles into one framework, so every type and file name in it names the provider. A new file is `Acme<What>.swift`, and a new type is `Acme<What>`.
- An actor lists its conformances in an extension, as `extension AcmeLoopbackListener: AcmeCallbackListening {}`.

`tools/new` does not copy the other provider's tests, because they test its values. Write tests of the new sign-in's pure parts in `signin/tests/`, as `providers/claude/signin/tests/AnthropicRefreshTests.swift` tests Claude's refresh. Work each expected value by hand from the provider's documentation. `make test` runs them: the test target compiles each provider's `signin/` whole, its tests included. A test imports Foundation, `QotaFolioCore` and Testing only, and reaches no server.

## Step 8. Record real answers

A fixture starts from a real answer. `tools/capture` writes the answers that a store kept. It sends no request and needs no sign-in.

1. Build a development copy of the app, as "Build from source" in `README.md` says. It is signed with your own team, and it keeps its own store and Keychain items apart from an installed QotaFolio.
2. Run it. In the panel, add an account of the new provider. The provider's page opens.
3. Let the app ask. Until the parser is written, every answer fails with its bytes, and the store keeps each answer whole.
4. Write the answers into a folder:

   ```
   tools/capture ~/Library/Application\ Support/net.c2coast.QotaFolio.dev/history.sqlite --into /tmp/acme --provider acme
   ```

Capture at least the usual answer, an answer at a limit, and an answer with no limit.

If the provider is made up, or you cannot sign in, write each answer by hand in the shape that the provider's documentation shows. Say so in your report.

## Step 9. Write the fixtures

A fixture pair is `<state>.raw.json`, one answer as it came, beside `<state>.reading.json`, what it must give. Name the pair for the state it shows, such as `week-at-limit`. Delete `usual.raw.json` and `usual.reading.json`, or make them one of your pairs.

The repository is public. Before you commit a raw answer, make up every number, time, name and id in it. The check refuses an email address, an id in the shape of an account id, and a home path in a fixture.

Work out `<state>.reading.json` by hand from the raw answer. Never run the parser to make it. It holds `why`, a sentence that says what the pair shows, and then one of three things:

- The reading: `limits`, each limit that the answer states, in the order sent. A limit has `period`, which is `"week"`, `"session"` or a number of seconds, `used`, a percent, `resets`, an ISO 8601 time, and `severity`, which is `normal`, `warning` or `critical`. Leave out what the answer does not state. A limit of one model also has `model`, the model's name. A limit of a kind the app does not know has `label`, the provider's own word for it. Then `plan`, `extraUsage` and `credits`, when the answer states them.
- `fails`: the reason the parser gives for an answer it cannot read.
- `refused`: what the status says before any parse. 401 is `unauthorized`, 429 is `rateLimited`, a status from 201 to 299 is `invalidPayload`, and every other status but 200 is `unavailable`.

`status` is the status the answer came with. Leave it out for 200.

```json
{
  "why": "A team account with a session, a week at its limit, and a daily limit of a kind the app does not know, under Acme's own label.",
  "limits": [
    { "period": "session", "used": 12, "resets": "2026-12-01T13:00:00Z" },
    { "period": "week", "used": 100, "resets": "2026-12-05T07:00:00Z" },
    { "label": "Images", "period": 86400, "used": 40 }
  ],
  "plan": "Team"
}
```

```json
{
  "why": "A sign-in Acme no longer accepts. The status 401 decides before any parse.",
  "status": 401,
  "refused": "unauthorized"
}
```

The fixture test reads every pair of every provider, so a fixture needs no test of its own.

## Step 10. Write the parser

`parse.swift` declares the provider's type, such as `Acme`, with its parser:

```swift
public static func parse(_ answer: Data, of account: AccountID, at moment: Date) throws(ParseFailure) -> SentReading
```

It turns the answer into a `SentReading` of that account, true at that moment, with Foundation and Kit alone. `SentReading` is in `kit/model/SentReading.swift`, and `ParseFailure` in `kit/model/ParseFailure.swift`. A limit's kind is in `kit/model/Limit.swift`: `.week`, `.modelWeek(_:)`, `Limit.Kind(model:period:)` for a session or a model's session, and `Limit.Kind(label:period:)`. A period is `.week`, `.session` or `.other(seconds:)`. It sends nothing, reads no clock and holds no sign-in. Three rules hold for every parser:

- A limit that the answer does not contain is absent. It is never zero.
- A row is classified by the kind the provider sends, never by a label or a plan name. A row of a kind the app does not know is kept under the provider's own label, `Limit.Kind(label:period:)`: the name it sends for the row, or else its kind word made readable, `weekly_omelette` as "Weekly omelette".
- An answer it cannot read throws `ParseFailure(answer, "the reason")`, which carries the answer's bytes. The store keeps them, and a later parser reads the past again.

Read each value of the answer with `Wire.number`, `Wire.text` and `Wire.readable` from `kit/model/Wire.swift`, which read a number, a word and a kind word the same way for every provider.

`providers/claude/parse.swift` and `providers/codex/parse.swift` are the two parsers. Read both before you write yours.

Then run both:

```
make check
make test
```

`make test` builds the app and runs every test, with nothing on screen, in a few minutes. Its last line starts with `test: pass` or `test: fail`. The whole log is `.build/test.log`. A fixture that gives something else names its file and its field.

## Step 11. Prove what a person sees, with a recording

A recording is the app's world at one moment: the accounts, their history and the answer that each request is given. `make test` runs every recording in `recordings/usage/` through the launch that the app runs, with the real Collector, the real parser and no network, and holds each card to the words written beside it. `recordings/usage/two-accounts/` is one to copy.

1. Make `recordings/usage/<name>/recording.json`. It holds the `moment` and its `zone`, and an account of the new provider by a made-up name, with `"provider": "acme"`. Give the account a `signIn` of made-up tokens, with an `account` when the usage request sends `.signInAccount`. Give it a `history`, and its `answers` by endpoint, `"acme.usage"`, each with a `status` and a `file` in `answers/`.
2. Write the answer files from your fixtures.
3. Work out by hand what the card says at that moment, by the rules below, and write it in `says.txt`.
4. Run `make test`. When a card says something else, the test prints both:

   ```
   ↳   said.cards → [home, Acme | Team. Session, 12% used, resets Tue 13:00. Images, 1 day, 40% used.]
   ↳   says.cards → [home, Acme | Session, 12% used, resets Tue 13:00. Images, 40% used.]
   ```

   Work the card out again to find which one is wrong. Never copy the card's words into `says.txt` unread.

A card says these lines, in this order:

- The account's name and the provider's `name`, on one line: `home, Acme`. Each line after it is two spaces in.
- The plan, when the answer states one, as a line of its own: `Team.`
- Each limit of the newest reading, in the order sent: its title, the percent used, the reset when the answer states one, and the verdict for the week and a model's week. The line ends with a full stop: `Session, 12% used, resets Tue 13:00.`
- The title is `Weekly` for the week, the model's name for a model's week, `Session` for the session, and the model's name and `session` for a model's session. A labelled limit is titled as a model's is, by its label. A limit of any other length says its length after the label: `Images, 1 day`. A length is in whole days from a day on, and in whole hours below.
- The percent is the whole percent, rounded down: 99.9 is `99%`.
- A time is the day and the time in the recording's zone: `Tue 13:00`. A time seven days or more from the moment's day says its date too: `Wed 9 Dec 21:00`.
- A limit of any other length than the week and a model's week has no verdict. The words of a week's verdict are the Engine's: read `two-accounts/says.txt`, which works them by hand.

The rules are code in `kit/engine/week/Now.swift`, where `Said` makes each row and `title` names it, `kit/model/TimeWords.swift`, `kit/model/Whole.swift` and `app/views/panel/CardWords.swift`, which puts the card's lines together.

To see the card on screen, the verify skill runs a recording on the stage, with `qfv launch <name>`, and `qfv qota status` prints what `qota` says. A launch puts the app in the menu bar of the Mac it runs on, so ask the Mac's owner first. Read `.claude/skills/verify-qotafolio/SKILL.md` before you do.

## When the check says no

Each line names the file and the line, and then what to do. These are the lines a new provider meets, as the check prints them for a provider named acme that was copied from codex.

### The lines of `make check`

- `providers/acme/provider.json:3 is not filled in: write the provider's name, as the app says it, such as Anthropic.`
  Write what the line says, in place of the whole string or comment that holds `FILL:`.
- `providers/acme/signin/AcmeSignIn.swift:3 names Codex, which is providers/codex/. A provider's folder says only its own provider's words and values: write Acme's own, or remove what Acme does not need.`
  Make the line say what the new provider does. A fixture may name anything, and is not read by this rule.
- `providers/acme/provider.json:1 is not filled in yet. make check names each FILL in it, with what to write there. Then run tools/gen.`
  Fill in each `FILL:` of `provider.json`, as step 3 says, then run `tools/gen`.
- `providers/acme/mark.xcassets/ProviderMarkAcme.imageset/ProviderMarkAcme-light.svg:1 is not filled in: draw Acme's mark for the light look, in the viewBox 0 0 26 26, as providers/codex/mark.xcassets/ProviderMarkOpenAI.imageset/ProviderMarkOpenAI-light.svg is drawn.`
  Replace the file with the provider's mark, as step 4 says.
- `providers/acme/provider.json:1 mark is ProviderMarkAcmeCorp, and providers/acme/mark.xcassets holds no ProviderMarkAcmeCorp.imageset. The mark is the image of the provider's own asset catalog, mark.xcassets: name the imageset there, or make it as the other providers' are. Then run tools/gen.`
  Put back the `mark` that `tools/new` wrote, which is the name of the imageset in `mark.xcassets/`.
- `providers/acme/provider.json:1 id is "Acme". The id is what the store and the Keychain call the provider: lower-case letters and digits that Swift can name, such as anthropic. It never changes once a store holds it. Then run tools/gen.`
  Put back the id that `tools/new` wrote. Every other field of `provider.json` is refused in the same form: the field, its value, and what it must be.
- `kit/model/Providers.swift:7 differs from what tools/gen makes of providers/*/provider.json. Change providers/*/provider.json, never the generated file, then run tools/gen.`
  You changed `provider.json` and did not run `tools/gen`, or you edited a generated file. Run `tools/gen`.
- `providers/acme/helpers.swift:1 is not one of the files a provider folder holds: provider.json, request.swift, parse.swift, fixtures/, signin/ and mark.xcassets/. Move the code or the data into one of them.`
  A helper of the parser goes in `parse.swift`, and a file of the sign-in goes in `signin/`.
- `providers/acme/request.swift:1 is missing. A provider folder holds provider.json, request.swift, parse.swift, fixtures/, signin/ and mark.xcassets/.`
  Put the file back. `tools/new` wrote each one.
- `providers/acme/parse.swift:50 imports Network. providers/ may import only Foundation, Kit. A provider turns its answer into Kit's values, with Foundation alone. The Collector sends its request, the vault keeps its sign-in, and the Recorder keeps what it reads.`
- `providers/acme/parse.swift:51 uses Date(). A provider is pure. Take now as a parameter: the moment the answer came.`
- `providers/acme/parse.swift:52 uses URLSession. A provider describes its request. The Collector sends it.`
- `providers/acme/parse.swift:53 uses the preferences. A provider reads no setting. What it needs comes in its answer.`
  The parser and the request read only what they are handed. Use `moment` for the time, and put the address in `request.swift`.
- `providers/acme/signin/AcmeWorse.swift:2 imports GRDB. providers/acme/signin/ may import only CryptoKit, Foundation, Kit, Network, QotaFolioCore. A sign-in flow opens the provider's page through the browser it is handed, hears the answer, and trades it for tokens over the transport it is handed, at the addresses its provider.json names in Kit's catalog. What reaches the Mac is in app/signin/system/.`
- `providers/acme/signin/AcmeBad.swift:4 uses Date(). A sign-in flow takes now as it is handed, so the app has one clock.`
- `providers/acme/signin/AcmeBad.swift:4 uses URLSession. A sign-in flow sends through the transport it is handed. app/collector/system/ holds the URLSession transport.`
- `providers/acme/signin/AcmeWorse.swift:5 uses the Keychain. A sign-in flow returns its tokens. The vault in app/vault/ keeps them.`
- `providers/acme/signin/AcmeWorse.swift:5 uses kSecClass. Only the vault touches the Keychain. Ask the vault in app/vault/, which keeps every sign-in.`
  The sign-in uses what `ProviderEnvironment` hands it: `transport`, `appVersion`, `now`, `clock`, `random`, `browser` and `log`. It returns the tokens, and the vault keeps them.
- `providers/acme/signin/AcmeWaiter.swift:3 lists the conformances of the actor AcmeWaiter in its declaration, which Swift refuses in some builds. Write actor AcmeWaiter {, and beside it extension AcmeWaiter: Sendable {}.`
  Do what the line says.
- `providers/acme/fixtures/private.raw.json:1 holds an email address. The repository is public. Write a made-up address at example.com.`
- `providers/acme/fixtures/private.raw.json:1 holds an id in the shape of an account id. The repository is public. Write a made-up name such as account-a.`
- `providers/acme/fixtures/private.raw.json:1 holds a home path. The repository is public. Write the path from ~ instead.`
  Make up the value. Make up every other number, time and name in the answer too.
- `providers/acme/signin/AcmeLong.swift:401 has 402 lines, over the budget of 400. Split it into files that each do one job.`
  Split the file. Each new file and type names the provider.

### The lines of `make test`

- `↳ providers/acme/fixtures/week-at-limit.raw.json: limit "week": expected 99 percent, got 100 percent.`
- `↳ providers/acme/fixtures/week-at-limit.raw.json: plan: expected "team", got "Team".`
- `↳ providers/acme/fixtures/no-limits.raw.json: expected the failure "the answer has no limit", got the failure "the answer holds no limit".`
  Work the reading out again from the raw answer. If the expected file is right, the parser is wrong. Never copy what the parser gave into the expected file.
- `↳ providers/acme/fixtures/alone.raw.json: no reading written beside it.`
  Each raw answer has its expected file, of the same name with `.reading.json`.
- `↳ acme: the cards`, where `acme` is the recording's folder, with the two lines `said.cards` and `says.cards` beside it.
  A card of a recording says other words than its `says.txt`. Step 11 says what to do.
- A Swift compiler `error:` line.
  It names the file and the line. Read the whole log in `.build/test.log`.

## Done means

- `make check` ends in `check: pass`, and `make test` ends in `test: pass`.
- Your change is the folder `providers/<name>/`, the five files that `tools/gen` writes, and a recording in `recordings/usage/`.
- Your report says where each raw answer came from: `tools/capture`, or written by hand from the provider's documentation.

If your change is larger than that, say why in your report.
