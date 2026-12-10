# QotaFolio

QotaFolio is a macOS menu-bar app. It shows how much usage each AI account has left, and when each limit runs out.

Version 1.0.0's code is in `Sources/`, the old tree, and much of the app still runs on it. The next version is built beside it, in the new tree, which is every other folder. Put new code in the new tree. The owner decides what the product is, and the work runs on his Mac.

This page is a map. The detail is in the code: a file or a type says what it is in the comment at its head. `project.yml` says which target compiles each folder.

## The folders

| Path | What it holds |
|---|---|
| `Sources/` | The old tree: version 1.0.0's app, the `qota` command and their libraries. |
| `kit/` | Pure Swift, the target `Kit`: the values, the Engine, what the app says of an account at a moment, and the Room, in `kit/room/`. It uses Foundation only, and reads no clock and no file. |
| `providers/` | One folder for each provider. |
| `plugin/` | The Claude Code plugin, in TypeScript, whose code is the mod, `plugin/mod/`: the tool `usage`, whose answer is what `qota usage` prints; the tool `room`, whose answer is the app's Room; one fixed sentence at the end of the Agent tool's description; and the Room's watch on each agent, which posts each agent's statement to the app's socket. |
| `app/` | The app's code in the new tree, one folder for each part, such as `recorder/`, `vault/`, `collector/`, `hub/`, `signin/`, `stage/` and `views/`. |
| `design/` | `tokens.json`: every design value, with its why. `tools/gen` writes the values into Kit's `Tokens`. |
| `checks/` | The rules, as node tests. |
| `tools/` | `forecast`, `migrate`, `capture`, `gen`, `standin` and `hub`, and the release lane in `release/`. `standin` runs a Claude Code session against a stand-in model, and with `--limits <epoch>` the model sends a week that resets at that time. `hub` runs the app's real hub on a socket it is given, with no app. Each tool says what it does at its head. |
| `recordings/` | `usage/<name>/`: the recordings the stage runs. `room/<name>/`: a stand-in session's events, as the mod took them, and its posts. |
| `Assets/`, `docs/` | The app icon. The release documents and the pictures in `README.md`. |
| `project.yml` | The XcodeGen spec. It includes the generated `project-providers.yml`. `Package.swift` builds the old tree's libraries, `QotaFolioModel` and `QotaFolioCore`. |
| `.claude/skills/verify-qotafolio/` | The verify skill, which proves the app on the stage with its script `bin/qfv`. |

## The words

- **The old tree** is `Sources/`. **The new tree** is every other folder except `.claude/`.
- **A provider** is a folder `providers/<name>/`. It holds exactly `provider.json`, what the provider is as data, `request.swift`, its usage request, `parse.swift`, its parser, `fixtures/`, `signin/`, its sign-in flow, and `mark.xcassets/`, its mark. `tools/gen` writes the catalog of providers from the folders, so no list outside a folder names a provider. Every sign-in compiles into one framework, so the files and types in `signin/` carry the provider's name, such as `ClaudeSignIn`.
- **A reading** is what one poll of an account said: each limit, how much of it is used, and when it resets. **A limit** is the week, a model's week, a session, or another length that a provider sends.
- **The Engine** forecasts an account's week from its readings. It is in `kit/engine/forecast/`.
- **The Recorder** is the one writer of the store, `history.sqlite`. It is the library `Store`. **The vault** is the one keeper of the sign-ins. **The Collector** asks each provider for each account's usage, in one loop for each account. **The pace**, in `app/collector/pace/`, is the one function that says when an account is next asked. **The hub** is the app's one socket, `hub.sock` in the support folder: a Claude Code session posts to the Room through it, and `qota room` asks through it. The app starts it while it holds its single-instance lease, through `app/hub/host/`, and runs on without the Room when it cannot. Each is a folder of `app/`.
- **The Room** is every agent of every Claude Code session that posts to the app, with its model, its effort, its context and what it is doing. **A statement** is what a session says of its agents, **a post** is a statement sent to the hub, and **a seat** is the place in the Room of one Claude Code process. Kit keeps the Room in memory, in `kit/room/`, and writes its text once: `qota room` and the `room` tool print that text. The mod learns the socket's path by running `qota socket` through the link, and posts to it.
- **The session's limits** are the limits of the plan a Claude Code session runs on, which Claude Code reads from the answers to the session's requests. Once the mod knows them, each post of the session carries them. **The session's week** is when the all-models week of those limits resets. For each post, the hub tells the app the session's week. Kit says which signed-in accounts of Claude the week falls on, and `SessionWork`, in `app/accounts/`, reports the session's work on them to the Collector. The Collector then asks each of them as soon as its newest reading is 180 seconds old. The `usage` tool hands the week to `qota usage` in `QOTA_SESSION_WEEK`, and the text names the session's account when exactly one account has that week.
- **The identity** is the app's bundle identifier: `net.c2coast.QotaFolio`, with `.dev` added for a development build. `AppIdentity` derives every name the app owns from it.
- **The link** is `~/.local/bin/qota`, which points at the `qota` inside the running app. The plugin runs `qota usage` and `qota socket` through it. The release identity remakes it at every launch, and a development build or a lane keeps none. `app/link/` holds it.
- **The stage** is the real app on a recording instead of the Mac. It reaches no network and no login Keychain. A Debug build runs it under **a lane**, an identity of its own such as `net.c2coast.QotaFolio.dev.verify`.
- **A fixture** is data in a `fixtures/` folder. **A fixture pair** is a provider's answer as it came, `<name>.raw.json`, beside what it must give, `<name>.reading.json`, which is worked out by hand. The header of `app/providers/tests/Expected.swift` says what a `.reading.json` holds.
- **A recording** is the app's world at one moment, in `recordings/usage/<name>/`. It holds the accounts, their history, the answer each request gets, and `says.txt`, what the panel says, which is worked out by hand.
- **The frozen record** is `kit/tests/fixtures/usage-history.json`: nine days of the owner's two accounts. **The prototype** and **the chart page** are the web prototypes that the Engine and the graph follow. Their answers on the record are frozen in the same folder, and nothing in this repository writes them.
- **A rule** is a node test in `checks/` that reads the source. **A wall** is a rule about one folder: the modules its Swift may import, and the calls it may not make. A new wall, or a new call a wall refuses, is a row in `checks/walls.mjs`. Any other new rule is a file `checks/<name>.test.mjs`. **A breach** prints as `file:line` and then the fix.
- **A hostless test** puts nothing on screen and leaves the login Keychain alone.

## The rules

`make check` runs every rule in `checks/`. Each line names the file that holds the rule.

- The Swift of each folder keeps to its wall. `walls.mjs` lists the walls, and `walls.test.mjs` checks them. For example, Kit and the pace read no clock, a provider sends no request, the Collector reaches the Mac only through `app/collector/system/`, and the stage reaches no network.
- The hub is transport: `app/hub/` imports only Darwin, Dispatch, Foundation and Kit, runs no program, sends no request to a server, reads no home folder and writes no store. It tells its host the session's week of each post it takes. The Room's rules and its text are Kit's. The host, `app/hub/host/`, imports only Foundation, Hub, Kit and OSLog. Both are walls in `walls.mjs`.
- The plugin gives Claude two tools, `usage` and `room`, and one sentence at the end of Agent's description, which a `tool.describe` hook on Agent adds. It learns its session's limits at the session's start and at each `session.measure`. It puts a `tool.call` hook only on its own two tools, hooks no event that Claude Code 2.1.332 does not know, writes no file, runs only a `qota` inside an app's bundle, and sends a request only to the app's socket, with a wait of 300 ms for a post: `plugin.test.mjs`.
- The mod replays two recorded stand-in sessions and gives each recorded post back: three levels of agents in `room.test.mjs`, and a session with its limits in `room-limits.test.mjs`. Kit's tests read the same posts into values worked out by hand, so each recording is held from both sides. The mod's other expected values are worked out by hand from the stand-in's script.
- A target imports only a module that it depends on. The compiler refuses any other import, because `project.yml` sets `DIAGNOSE_MISSING_TARGET_DEPENDENCIES` to an error. A new folder that others import is a library with its own target, as `Store` and `Hub` are.
- Only `app/vault/` touches the Keychain: `keychain.test.mjs`.
- The app opens a page or another app only through the browser edge, `BrowserOpening`: `browser.test.mjs`, which reads the old tree too.
- A fixture or a recording holds no email address, account id or home path, because the repository is public: `privacy.test.mjs`. It finds only addresses, ids in the shape of a UUID and home paths, and its breach says what to write instead.
- Every test is hostless: `hostless.test.mjs`.
- The app runs outside the App Sandbox: `entitlements.test.mjs`.
- The build number in `project.yml` is a whole number above 100. Version 1.0.0 updates only to such a number: `version.test.mjs`.
- A provider's folder holds exactly its six names, and `providers/` holds nothing else: `shape.test.mjs`.
- An actor lists its conformances in an extension, never in its declaration: `actors.test.mjs`, which says why.
- A hand-written code file in the new tree has 400 lines at most: `size.test.mjs`.
- A generated file holds exactly what `tools/gen` writes from its source, and is committed. Edit the source and run `tools/gen`, never edit the file: `generated.test.mjs`.
- Outside tests, the new tree's Swift writes no font size and no colour as a number. It reads `Tokens`: `design.test.mjs`.

Other checks hold these rules:

- A release holds none of the stage. `tools/release/no-stage.sh` reads every export.
- Version 1.4.0 still opens a store and reads a Keychain item that a later build writes, so a person can go back to 1.4.0. The tests of `app/recorder/` and `app/vault/` hold the bytes.

No check holds these rules, so keep them yourself:

- A new rule arrives with the code that it fences. Show it red once: run `make check` on code that breaks the rule, and see the breach.
- Read an answer you copy from a provider before it becomes a fixture. A name, a token or an organization in it passes `privacy.test.mjs`.
- A test's expected value comes from the owner's data, a case worked out by hand, or the prototype. It never comes from the code that it tests.
- A new top-level folder adds its prefix to `.ci.toml` in the same pull request. If a rule reads the folder, its list has `node`.

## Proving a change

`make test`, the verify skill's `qfv build` and `qfv room`, and the tools all write `QotaFolio.xcodeproj`. Run only one of them at a time in a worktree.

1. Run `make check`. It takes about a second. Its last line starts with `check: pass` or `check: fail`.
2. If you changed Swift, run `make test`. It builds the app unsigned with its tools, and runs `KitTests`, `GraphTests`, `AppTests` and `HubTests`. It also runs every fixture pair, and holds every card to its recording's `says.txt`. It takes minutes. Its last line starts with `test: pass` or `test: fail`.
3. If you changed the forecast or its sentences, run `tools/forecast`. It prints every poll's verdict on the frozen record, and the score. `--at after-banked-reset` prints one moment as the app says it.
4. If you changed the graph, run `tools/forecast --draw after-banked-reset`. It writes a PNG and prints its path. Read the file. `--dark` and the other flags set the look.
5. If you changed a parser or a fixture, run `make test`. Then run `tools/capture <store> --replay` on a store that holds real answers, such as the installed app's, `~/Library/Application Support/net.c2coast.QotaFolio/history.sqlite`. The tool opens it to read only. Each line is `same`, or a difference that your change explains.
6. If you changed the Recorder or the migration, run `tools/migrate --from <folder> --into /tmp/<name>.sqlite` on a copy of version 1.0.0's files. Then run `tools/forecast --json` on the folder and on the store. The two print the same lines. Never point `tools/migrate` at the live files.
7. If you changed a design value, edit `design/tokens.json`, run `tools/gen`, and commit both files.
8. If you added a provider, copy the folder of a provider with the same kind of sign-in under the new name. Rename the provider in its files and types, and write its `provider.json`. Run `tools/gen`, which says what is wrong in a `provider.json`. Then run `make check` and `make test`, and add a recording.
9. If you changed what a person sees or does, prove it on the stage. Read `.claude/skills/verify-qotafolio/SKILL.md`, run its `bin/qfv launch <recording>`, and follow the recipe in the skill's `features/` for what you changed. A launch puts an item in the owner's menu bar, so ask him first. If what a card says changes, change the `says.txt` of each recording that shows it, by hand.
10. If you changed the Room, the hub or the mod, run `make check`, and `make test` for the Swift. Then run the verify skill's `bin/qfv room`, and `bin/qfv room --build 2.1.332` for the oldest build in use. It launches no app, so it needs nobody's word. It takes about a minute, and its last line starts with `room: pass` or `room: fail`. Its recipe, and what it holds, are the skill's `features/room.md`.

To build without tests, follow "Build from source" in `README.md`. The build needs no signing.
