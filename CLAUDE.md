# QotaFolio

QotaFolio is a macOS menu-bar app that shows how much usage each AI account has left. Most of the app is still the code of version 1.0.0, in `Sources/`. The rebuild puts the next version in new folders beside it.

## The folders

| Path | What it holds |
|---|---|
| `Sources/` | The code of version 1.0.0: the app, the `qota` command and their libraries. |
| `kit/` | The new tree's pure Swift, the `Kit` target. It uses Foundation only and has no clock and no files: the time comes in as a parameter. `tools/forecast` links it. `QotaFolioKit` links it into the app, once. |
| `kit/design/` | The design values as Swift. `Tokens.swift` is generated from `design/tokens.json`, and `Design.swift` holds their shapes and `Level`, the three steps of a level. |
| `kit/model/` | The values: `Percent`, `ResetTime`, `Limit`, `Reading`, `Verdict`, `Fall`, `Forecast`, `AccountForecast`, `WeekPicture`, `TimeWords`, `Whole`, `AccountNow`, `SpentLimitBack`, `SentReading`, `Asking`, `NoReading`, `Account`, `WatchSpan`. |
| `kit/engine/forecast/` | The Engine: the verdicts of the week and the model's week at every poll, the falls, and the score against what then happened. |
| `kit/engine/week/` | The week picture at any moment, the account's forecast, the two sentences that say them, the account now, a spent limit that is back, and the account's score. |
| `kit/tests/` | The Swift tests of `kit/`, the `KitTests` target. `fixtures/` holds the frozen record, its named moments, and the answers of the prototype and of the chart page on it. |
| `app/` | The app's code in the new tree. The app compiles `app/lease/`, `app/settings/legacy/` and `app/settings/hidden/`, and signs with the entitlements file in `app/main/`. Its framework `QotaFolioKit` compiles `app/recorder/` with `legacy/`, `app/poll/`, `app/accounts/`, `app/vault/`, `app/collector/` with `system/`, `app/views/panel/` and `app/views/menubar/`, and links Kit, the graph and GRDB, once each. `qota` compiles `app/settings/hidden/`, `app/recorder/` with `legacy/`, `app/poll/Sent.swift` and `app/accounts/StoredAccounts.swift` too, links Kit, and finds GRDB where the app embeds it. Tools and tests link the other folders. |
| `app/main/` | The app's entitlements file, and `tests/AppIdentityTests.swift`, the part of `AppTests` that pins the names `AppIdentity` derives. |
| `app/lease/` | The lease. `tests/` holds its tests, in `AppTests`. |
| `app/settings/legacy/` | The carry. `tests/` holds its tests, in `AppTests`. |
| `app/settings/hidden/` | The hidden accounts: the key under which the app keeps the list in its preferences domain, and the filter that leaves them out of `qota status`. `tests/` holds its tests, in `AppTests`. |
| `app/recorder/` | The Recorder: the one writer of `history.sqlite`, through GRDB 7.12.0, which only this folder imports. It keeps the accounts, every reading as sent, each provider's answer once for each content, every asking and how it ended, the watch spans, and each run of the migration from 1.0.0. Its calls take Kit's values and their time from the caller, and run on the store's own queue. `QotaFolioKit`, `qota`, `AppTests`, `tools/forecast` and `tools/migrate` compile it, without `tests/`. `tests/` holds its tests, in `AppTests`, with 1.0.0's catalog and books written by hand and checked against the bytes 1.0.0's encoders wrote. |
| `app/accounts/` | The accounts on the store. `AccountCatalog` is the list every part of the app reads through the old tree's `AccountCataloging`, kept by the Recorder, with the list's rules. `StoredAccounts` is the one rule that turns the store's answer into the load state, missing, loaded or unreadable, on which the sweep of the Keychain rests. The app and `qota` both read the store through it. `tests/` holds its tests, in `AppTests`, on stores in a temporary folder. |
| `app/vault/` | The vault, the one code that touches the Keychain. `QotaFolioTokenVault` keeps every sign-in as an envelope in the item store it is handed, refreshes it over the network it is handed, sweeps the items no account names at launch, and ends a grant at a disconnect and at Remove My Data. `KeychainTokenStore` keeps the items in the login Keychain, under the service the runtime derives from the identity, and `InMemoryItemStore`, in Debug builds only, keeps them in memory. The vault's contract, `TokenVault` and the token types, stays in the old tree's `QotaFolioCore` until P12, because the providers' parsers read it. `QotaFolioKit` and `AppTests` compile the folder, and no other target: `qota` holds no token. `tests/` holds its tests, in `AppTests`, on the item store in memory, with 1.4.0's items written by hand and checked against what the encoder writes. |
| `app/collector/` | The Collector: the polling engine `UsagePollingEngine`, an actor that asks each account's provider for its usage with the vault's token, one flight at a time, asks once more after a refused token, and backs off after a failure or a rate limit; the accounts store `AccountsStore`, which the panel, the menu bar and the alerts read through `AccountsStoring`, and which keeps the account set, starts each account's next poll on the pace, and records every settled poll through `UsageRecord`; the pace, `AdaptiveCadence` and `PollingPolicy`; the transport's contract, `CancellableHTTPTransport`, and the endpoint guard that every credentialed request passes. It reads no clock, no network and nothing of AppKit: it takes the `PollClock`, the transport and the Mac's conditions as parameters. `QotaFolioKit` compiles the folder with `system/` and without `tests/`, `AppTests` compiles it whole, and no other target compiles it. Its tests go in `tests/`. The two usage clients, the provider registry and the sign-ins' own parts stay in the old tree for now. |
| `app/collector/system/` | The Collector's edges: the URLSession transport, the continuous clock `ContinuousPollClock`, the network path monitor, the App Nap lease, the observers of the Mac's sleep, screens, session lock, power, heat and clock, and `ProductionUsagePollingSystem`, which wires the engine and the store to them. Only this folder of the Collector imports AppKit, CoreGraphics or Network. |
| `app/poll/` | The old tree's poll in Kit's words, and back: a `UsageSnapshot` as a `SentReading`, a settled poll as an `Asking`, and each failure phase as one `NoReading`. The polling store records every settled poll through it, and the card's face is rebuilt through it from the store's newest reading. `tests/` holds its tests, in `AppTests`, through a store in a temporary folder. |
| `app/recorder/legacy/` | The reader of version 1.0.0's files: the trace and the snapshots, as the files' bytes, into each account's readings, each apart as sent readings, and `catalog.json` into the accounts, as strictly as 1.0.0 read it. The migration and `tools/forecast` read the files through it. |
| `app/views/panel/` | The card's views on Kit's value: each limit's row, `LimitRows`, and the tapped part, `OpenedWeek`, the graph with its two sentences. The old tree's card list builds each account's `AccountNow` once a minute of the panel's clock and once a change of its readings, and hands it to the card. |
| `app/views/menubar/` | The menu bar's strip on Kit's value: `Strip`, a battery for each account with the tooltip and the spoken label from `AccountNow.MenuBar`, and the Core Graphics drawing of the batteries. The week is the default, `StripShows.standard`. `tests/` holds the tests of `Strip`, in `AppTests`. |
| `app/views/panel/graph/` | The Ceiling graph, the `Graph` target: its geometry, its colours in every look from the design values, the view that draws them and what it says aloud. `tests/` holds its tests, the `GraphTests` target, and the worst weeks. It also holds the one turning of a design value into a colour or a font, which the panel draws with too. `QotaFolioKit` links it into the app beside Kit, and `tools/forecast` links its own. |
| `design/` | `tokens.json`: the design values, every value that carries a decision of the look, each with its why. |
| `Assets/` | The app icon. |
| `project.yml` | The XcodeGen spec. XcodeGen writes `QotaFolio.xcodeproj` from it, and git ignores that project. |
| `Package.swift` | The Swift package of `QotaFolioModel` and `QotaFolioCore`, whose code is in `Sources/`. |
| `checks/` | The rules of the codebase, as node test files. |
| `Makefile` | `make check` and `make test`. |
| `tools/` | Scripts and tools. `tools/forecast` prints the forecast and its sentences on a recorded history, and draws the graph. It is the project's `forecast` target, which the app scheme builds too. `tools/migrate` runs the migration from 1.0.0 on any folders into any store, and prints a store's counts. It is the project's `migrate` target. `tools/gen` writes every generated file from its source. `tools/release/ship.sh` is the release lane. |
| `docs/` | The release documents and the pictures in `README.md`. |
| `.ci.toml` | The stacks of the landing check that read each path. |
| `.mcp.json`, `.xcodebuildmcp/` | The MCP servers a session in this repository starts, and the macOS tools of XcodeBuildMCP. |
| `.claude/skills/verify-qotafolio/` | The verify skill: the lab, driven by `bin/qfv`. Git ignores the rest of `.claude/`. |

## The words

- **The identity** is the app's bundle identifier. `AppIdentity` derives every name the app owns from it and the signing team: its App Group, its preferences domain, its Keychain service and its support folder. The release is `net.c2coast.QotaFolio`, and a development build adds `.dev`.
- **The lease** is a locked file in the identity's support folder. It lets one copy of each identity run. Version 1.0.0 keeps its own lease inside its sandbox container, where this lease cannot see it. So `AppDelegate` makes a second check: it refuses to start while another process runs with the same identifier.
- **The carry** copies the settings of version 1.0.0, once, from its sandbox container into the app's preferences domain.
- **The vault** is `QotaFolioTokenVault`: the one keeper of the sign-ins. It hands the polling engine an access token, refreshes it before it runs out or after the provider refuses it, once for any number of callers that ask at once, and never hands out a refresh token.
- **An item store** is `CredentialItemStore`: where the vault keeps its items, one for each account. `KeychainTokenStore` is the login Keychain's. Its service is the identity's, `<identity>.oauth-token-set`, and an item's account is `account/<the account's id>`.
- **The item store in memory** is `InMemoryItemStore`, in Debug builds only. It keeps the items in memory and answers as the Keychain store does wherever the vault can tell: a missing item, a listing, a refusal, and a partial read, in which the listing answers and the items do not. The vault's tests run on it.
- **An envelope** is `StoredTokenEnvelope`: one item's bytes, a binary property list of the sign-in's tokens, its revision, its provider and when it was received. Its bytes do not change, so that version 1.4.0 reads what a later build writes.
- **The Collector** is the polling engine and the accounts store, in `app/collector/`. It asks each provider for each account's usage, at the pace `AdaptiveCadence` sets, with the token the vault hands it, and hands each settled poll to the Recorder as an asking.
- **A flight** is one asking of one account by the engine: the vault, the request, one retry after the provider refuses the token, and the settlement. An account has one flight in the air at most.
- **The Collector's edges** are in `app/collector/system/`: the code that reads the Mac's clock, network, power and screens. The rest of the Collector takes the clock, the transport, the network path and the Mac's conditions as parameters. The observers of the Mac's notifications are the one edge the store installs itself, when it starts.
- **The sweep** is the vault's deletion, at launch, of every Keychain sign-in that no account names. A sign-in's Keychain name is made from its account's id. The sweep runs only when the accounts are loaded: the store opens, the migration from 1.0.0 ends, and the accounts are read, in that order, in `ProductionAppRuntime.make`. A store that never held an account is missing, and one that cannot say which accounts there are is unreadable; under either the sweep only counts.
- **The lab** is the fixture runtime, `FixtureAppRuntime`: the real app over invented accounts, which every Debug build carries. The verify skill drives it under its own identity, `net.c2coast.QotaFolio.dev.verify`, so it runs beside the installed app. It writes its scenario's accounts and askings into its own store, so `qfv qota` reads them: each poll an asking that read, and each failing poll status one more asking with its reason. Its panel reads the same askings.
- **The old tree** is `Sources/`. No rule reads it. Put new code in the new tree.
- **The new tree** is every folder except `Sources/` and `.claude/`.
- **A rule** is a test in `checks/` that reads the source of the new tree.
- **A wall** is a rule about one folder: the modules its Swift files may import and the calls they may not make. `checks/walls.mjs` holds the walls.
- **A breach** is one place that breaks a rule. It prints as `file:line` and then the fix.
- **A fixture** is data in a `fixtures/` folder. **A recording** is data in a `recordings/` folder.
- **A hostless test** puts nothing on screen and does not use the login Keychain.
- **The landing check** is the `check` of `c2coast/ci`. It runs once for each pull request, on a fresh clone, when the pull request lands.
- **A reading** is what one poll of an account said: each limit, how much of it is used, and when it resets.
- **A sent reading** is `SentReading`: a reading whole, as the provider sent it, with each limit's severity, the plan, the extra usage and the credits. Its `reading` is what the Engine reads.
- **The Recorder** is the one writer of `history.sqlite`, the store in the identity's support folder, `AppIdentity.historyStore(home:)`. The app opens it at launch, runs the migration until one has finished, records every settled poll in it as an asking, publishes each account's readings from it, beats a watch span every minute, and closes it at a quit and before Remove My Data. `qota` opens it to read only. The app writes none of 1.0.0's files, and only Remove My Data deletes them. A reading is kept once for its account, its source, its moment and its content. Where two sources read one account at one moment, the one that says more of the poll stands: a poll or a snapshot over 1.0.0's trace.
- **An asking** is `Asking`: one asking of a provider, with its trigger, how long it took, and how it ended, in a sent reading or in **no reading** with its reason, `NoReading`. A failed asking adds no reading and no number.
- **A watch span** is a stretch in which the app was running and awake. A beat extends the open span, and a beat that comes more than a gap after it opens a new one.
- **The migration** is `Recorder.migrate(from:at:)`: 1.0.0's folders into the store in one transaction, the accounts only into a store that never held one, and each run kept with its counts. The store tells a store that never held an account from one whose accounts were all removed, and a migration that failed or did not finish from both, so the sweep of the Keychain never runs on accounts that were never read.
- **A limit** is the week, a model's week such as Fable's, a session, or any other length a provider sends.
- **The Engine** makes a forecast from one account's readings: a verdict for the week and for the model's week at every poll. A limit of any other length has no verdict.
- **A fall** is a banked reset inside one week: points given back between two polls. One Fable point is half a weekly point.
- **Work** is a meter's reading plus the points falls gave back this week. It never falls inside a week.
- **The account's forecast** is `AccountForecast`: which limit the account meets first, and when.
- **The week picture** is `WeekPicture`: one account's week at one poll, as the graph draws it.
- **The sentences** are the two lines under the graph: what the forecast says, and what the record shows.
- **The time words** are `TimeWords`, and **whole numbers** are `Whole`. The sentences, the rows and the graph say every time and every number through them, so they never disagree. The time words are said at a moment: a time seven days or more from the moment's day says its date too, "Wed 26 Nov 21:00".
- **The account now** is `AccountNow`: everything the app says of one account at one moment. A row for each limit of the newest reading, the week picture and its sentences, or one sentence that says why there is no picture, the menu bar's week, and **why there is no reading** when the newest asking failed. Kit builds it from the readings, the account's newest asking and the time words, on this week and the poll before it. A forecast for a week whose reset has passed is not said, and nor is a run-out time that has passed.
- **Why there is no reading** is `AccountNow.Failed`: the reason of the newest asking, when it ended in no reading after the newest reading, its time, and one sentence, "No reading at Thu 14:05. The provider could not be reached." The last reading stays beside it, with its time. An account never read has the sentence alone. A later reading clears it. The card, the menu bar and `qota status` say the sentence and word no reason of their own; the store's newest asking is its one source, so a relaunch says the same.
- **A spent limit is back** is `SpentLimitBack`, the alert's condition: the newest reading reads a limit below 100 percent that the latest earlier reading carrying it read at 100. `SpentLimitBack.newest(in:)` finds it, for the alert and for `tools/forecast`. It is keyed by the account, the limit, the reset it was spent until, and how it came back.
- **The frozen record** is `kit/tests/fixtures/usage-history.json`: nine days of the owner's two accounts in version 1.0.0's file, with every time moved by a whole number of weeks.
- **A named moment** is a time of the frozen record with a name, such as `after-banked-reset`. `kit/tests/fixtures/moments.json` holds them.
- **The chart page** is the web prototype whose graph the owner picked, and **the prototype** is the pace prototype. Their answers on the frozen record are `chart-page.json` and `prototype.json` in `kit/tests/fixtures/`. The Engine departs from them on one rule: the minutes after a reset are not blocked. `prototype-after-reset.json` and `chart-page-after-reset.json` hold their answers with that one line changed, at each poll where it moves them. Nothing in this repository writes them.
- **The graph** is the Ceiling graph of one week picture: the work done, as a line under a ceiling that steps up at each banked reset. **The geometry** is `Ceiling`: everything the graph draws, in the chart's own points. The view only strokes it.
- **A fold** is a stretch of the time axis in which nothing could happen, drawn as a narrow strip. `TimeAxis` holds the rule and its widths.
- **A label** is a word inside the plot, placed by `Placement.swift`. A forecast's label takes a place by its own dot, nearer it than the marks of now, when one is free, and otherwise the first free place. A label with no free place is left out, never drawn over another label or the record, because the sentences say everything a label says. `LabelTests` checks the rule in every named moment and worst week, on both clocks, at the widths it names. It holds that two labels are kept in every week it knows: the time the first limit runs out, and the week's limit.
- **A look** is light or dark, with Increase Contrast or without, and with Reduce Transparency or without.
- **The contrast** is measured in every look, on the plate and on the band: 3 to 1 for the ceiling, 4.5 to 1 for every word. `ContrastTests` holds it.
- **A worst week** is a made-up week the record does not hold, run through the Engine. The header of `app/views/panel/graph/tests/WorstWeeks.swift` lists them.
- **A design value** is one entry of `design/tokens.json`: one value, or a value in each look it varies over, with its why. Kit's `Tokens` holds them in Swift. The panel and the graph turn them into colours and fonts in one place, `Colour.color(dark:)` in `Palette.swift` and `TypeRole.font` in `ChartType.swift`, so the plate the contrast tests measure is the plate on screen. The menu bar turns a colour into a `CGColor` in `app/views/menubar/MenuBarColour.swift`, and the panel a timing into an animation in `Sources/QotaFolioKit/Panel/PanelMotion.swift`.
- **A type role** is a size, a weight, and whether the digits are monospaced, such as `title` or `captionFigures`.
- **A generated file** is written by `tools/gen` from its source and committed. `kit/design/Tokens.swift` is one.
- **What the graph says aloud** is `SpokenGraph`: one VoiceOver element with the two sentences, and an audio graph of the week and the model's week.

## The rules today

- Each wall in `checks/walls.mjs` holds for its folder.
- No file of the new tree outside `app/vault/` imports Security or calls the Keychain. `checks/keychain.test.mjs` holds it.
- The Collector outside `app/collector/system/` imports no AppKit, CoreGraphics or Network, and calls no `Date()`, `ContinuousClock`, `URLSession`, `ProcessInfo` or notification center. The walls of `app/collector/` and `app/collector/system/` hold it.
- A fixture or a recording holds no email address, account id or home path. The repository is public.
- Every test is hostless.
- The app runs outside the App Sandbox. No entitlements file and no setting in `project.yml` asks for the sandbox or for a sandbox exception.
- The build number in `project.yml` is a whole number above 100, the build of version 1.0.0. Version 1.0.0 updates only to such a number.
- A hand-written code file in the new tree has 400 lines at most. A generated file does not count.
- A generated file holds exactly what `tools/gen` makes of its source.
- Outside tests and generated files, the new tree's Swift writes no font size and no colour as numbers. It reads `Tokens`.

## Proving a change

1. Run `make check`. It runs every rule in about a second. It prints each breach, then a last line that starts with `check: pass` or `check: fail`.
2. If you changed Swift, run `make test`. It builds the app scheme unsigned, `tools/forecast` included, and runs `KitTests`, `GraphTests` and `AppTests` with no host application. It prints each test, then a last line that starts with `test: pass` or `test: fail`.
3. If you changed the forecast or its sentences, run `tools/forecast`. It prints every poll's verdict for the week and the model's week, what then happened, and the account's two sentences. Then it prints the score of the week, of the model's week and of the account. Give it a path to read another history file, or a folder of version 1.0.0's files, whose snapshots give each account's newest poll. `--json` prints one line per poll with every number in full. `--at after-banked-reset` prints one named moment as the app says it: each account's rows, its sentences, its menu bar and any spent limit that is back. `--at "2025-11-18 23:45"` prints one time in the Mac's zone, `--at now` the present, and `--account A` keeps one account.
4. If you changed the graph, run `tools/forecast --draw after-banked-reset`. It writes the graph's part of the card at that moment to a PNG, and prints the two sentences and the file's path. Nothing opens on screen: read the file. `--dark`, `--increased-contrast`, `--reduce-transparency` and `--12-hour` set the look, `--width` the chart's width in points, and `--out` names the file. The graph and the sentences say times in the Mac's zone, so `TZ=America/New_York tools/forecast --draw …` draws a week in New York. A run after a change builds the tool through its scheme, in a few seconds once `.build/` holds a build; a run with nothing changed takes a tenth of a second.
5. If you changed what a person sees or does in the app, prove it on the app itself with the lab. Read `.claude/skills/verify-qotafolio/SKILL.md`. A launch puts the lab's item in the owner's menu bar, so ask him first.
6. If you changed the Recorder or the migration, run `tools/migrate --from <folder> --into /tmp/<name>.sqlite` on a copy of 1.0.0's files, then `tools/forecast --json` on the folder and on the store: the two print the same lines. `tools/migrate <store>` prints any store's counts, read only. Never point it at the live files.
7. To build with no tests, follow "Build from source" in `README.md`. The build needs no signing. The app scheme builds the app and `tools/forecast` together.
8. The landing check runs the same rules, because they are tests. It also builds the app and runs its tests.

## Changing a design value

1. Change the value, or add one with its why, in `design/tokens.json`.
2. Run `tools/gen`. It writes `kit/design/Tokens.swift`. Commit both.
3. Run `make check` and `make test`. A graph change shows in `tools/forecast --draw`. A change the app shows is proved on the app, as step 5 of "Proving a change" says.

Never edit `Tokens.swift` by hand: `make check` refuses it and names the command. A new kind of value, such as a new shape of colour, is a case in `kit/design/Design.swift`, a form `tools/gen.mjs` reads, and a case where it is turned into what is drawn: `Palette.swift` or `ChartType.swift`, and `MenuBarColour.swift` for the menu bar.

## Adding to the tree

- A new top-level folder adds its prefix to `.ci.toml` in the same pull request. If a rule reads the folder, its list has `node`.
- A new wall is a row in `checks/walls.mjs`. A new rule is a file `checks/<name>.test.mjs`.
- A rule arrives with the code that it fences. Show it red once on that code.
- A Swift test of `kit/` goes in `kit/tests/`. Its expected value comes from the owner's data, a case worked by hand, or the prototype, never from the code it tests.
