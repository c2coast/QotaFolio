# QotaFolio

QotaFolio is a macOS menu-bar app. It shows how much usage each AI account has left, and when each limit runs out.

Version 1.0.0's code is in `Sources/`, the old tree, and much of the app still runs on it. The next version is built beside it, in the new tree, which is every other folder. Put new code in the new tree. The owner decides what the product is, and the work runs on his Mac.

This page is a map. The detail is in the code: a file or a type says what it is in the comment at its head. `project.yml` says which target compiles each folder.

## The folders

| Path | What it holds |
|---|---|
| `Sources/` | The old tree: version 1.0.0's app, the `qota` command and their libraries. |
| `kit/` | Pure Swift, the target `Kit`: the values, the Engine, what the app says of an account at a moment, and the Room and its cards, in `kit/room/`. It uses Foundation only, and reads no clock and no file. |
| `providers/` | One folder for each provider. |
| `plugin/` | The Claude Code plugin, in TypeScript, whose code is the mod, `plugin/mod/`: the tool `usage`, whose answer is what `qota usage` prints; the tool `room`, whose answer is the app's Room; one fixed sentence at the end of the Agent tool's description; and the Room's watch on each agent, which posts each agent's statement to the app's socket. |
| `app/` | The app's code in the new tree, one folder for each part, such as `recorder/`, `vault/`, `collector/`, `hub/`, `signin/`, `stage/`, `views/`, `deck/` and `outside/`. |
| `deck/` | The Deck's page: static ES modules, in JavaScript and CSS. |
| `design/` | `tokens.json`: every design value, with its why. `tools/gen` writes the values into Kit's `Tokens`, and into `deck/tokens.css` and `deck/tokens.js`, which the Deck's page reads. |
| `checks/` | The rules, as node tests. |
| `tools/` | `forecast`, `migrate`, `capture`, `gen`, `standin`, `hub` and `replay`, and the release lane in `release/`. `standin` runs a Claude Code session against a stand-in model, and plays the casts of `tools/standin-casts/`. `hub` runs the app's real hub on a socket it is given, with no app. `replay` plays a recording of the Room through Kit into the Deck's page. Each tool says what it does at its head. |
| `recordings/` | `usage/<name>/`: the recordings the stage runs. `room/<name>/`: a stand-in session's events, as the mod took them, and its posts. `three-levels` and `limits` prove the Room, and the six others, each made from the cast of its name, prove the Deck. |
| `Assets/`, `docs/` | The app icon. The release documents and the pictures in `README.md`. |
| `project.yml` | The XcodeGen spec. It includes the generated `project-providers.yml`. `Package.swift` builds the old tree's libraries, `QotaFolioModel` and `QotaFolioCore`. |
| `.claude/skills/verify-qotafolio/` | The verify skill, which proves the app on the stage with its script `bin/qfv`. |

## The words

- **The old tree** is `Sources/`. **The new tree** is every other folder except `.claude/`.
- **A provider** is a folder `providers/<name>/`. It holds exactly `provider.json`, what the provider is as data, `request.swift`, its usage request, `parse.swift`, its parser, `fixtures/`, `signin/`, its sign-in flow, and `mark.xcassets/`, its mark. `tools/gen` writes the catalog of providers from the folders, so no list outside a folder names a provider. Every sign-in compiles into one framework, so the files and types in `signin/` carry the provider's name, such as `ClaudeSignIn`.
- **A reading** is what one poll of an account said: each limit, how much of it is used, and when it resets. **A limit** is the week, a model's week, a session, or another length that a provider sends.
- **The Engine** forecasts an account's week from its readings. It is in `kit/engine/forecast/`.
- **The Recorder** is the one writer of the store, `history.sqlite`. It is the library `Store`. **The vault** is the one keeper of the sign-ins. **The Collector** asks each provider for each account's usage, in one loop for each account. **The pace**, in `app/collector/pace/`, is the one function that says when an account is next asked. **The hub** is the app's one socket, `hub.sock` in the support folder: a Claude Code session posts to the Room through it, `qota room` asks through it, and the app learns the decks from it. The app starts it while it holds its single-instance lease, through `app/hub/host/`, and runs on without the Room when it cannot. Each is a folder of `app/`.
- **The Room** is every agent of every Claude Code session that posts to the app, with its model, its effort, its context and what it is doing. **A statement** is what a session says of its agents, **a post** is a statement sent to the hub, and **a seat** is the place in the Room of one Claude Code process. Kit keeps the Room in memory, in `kit/room/`, and writes its text once: `qota room` and the `room` tool print that text. The mod learns the socket's path by running `qota socket` through the link, and posts to it.
- **The Deck** is a strip of cards, one for each agent that a Claude Code session's main loop launched, twenty at most. Past twenty, `shownCards` in `deck/grid.js` says which cards leave. The window that puts it on screen is not built yet.
- **A card** is one agent on the Deck. The agents it launched sit at its foot, as **its family**. **The cards** are what Kit says of one session's room at one moment for the Deck: `Room.cards(for:at:)`, in `kit/room/`. The head of `Cards.swift` is their contract, field by field. **A deck** is one session's cards, with the session's id and its **focus**: whether its terminal pane has the focus, `focused`, `blurred` or `unknown`. Kit makes the deck of every session, `Room.decks(after:at:)`, and the head of `Decks.swift` says each field. The app reads the newest decks from `AppHub.decks`. The panel's cards are accounts, and this page calls one of them **an account's card**.
- **The Deck's page** is `deck/`. The app loads it through its scheme `deck:`. Its one entry is `show(cards)` in `deck/deck.js`, and its one input is the cards' JSON. Kit holds **the rules about meaning**, which say what a card says. The Deck's page holds **the rules about fit**, which need the width of a text or the size of the Deck.
- **The Deck's host** is the library `DeckHost`, in `app/deck/`. It draws the Deck's page in a `WKWebView`. A test or a tool uses a web view that no window holds.
- **The window's rules** are the library `DeckWindow`, in `app/deck/window/`. They are pure. They are the rules of the Deck's window that need no AppKit, no clock and no read of the Mac. The panel that puts the Deck on screen is the app's, and goes in a folder below this one with a wall of its own. It feeds the rules what it reads and draws what they say.
- **A place** is where the owner put the Deck: its offset from its iTerm2 window's bottom centre, and its size. **Home** is the Deck along the window's bottom, and a Deck with no place is at home. A place and the window's frame give the Deck's frame, kept on the screen. **The smallest sizes** are a staircase of corners that the Deck's page gives for the present count of cards. When they are larger than the stored size, the Deck shows at the smallest allowed size that holds it, and the larger size is not stored. **A gesture** is a press and a drag on the Deck, in one of nine zones. **The memory**, `DeckMemory`, keeps one place for each kind of reference as one value for the preferences, and keeps a kind it does not know.
- **The follower** says how often to look at iTerm2's window: never while no Deck shows, four times a second while it shows and nothing moves, and on every frame while something moves. **The binding**, `DeckBinding`, says which session's cards the Deck of each iTerm2 window shows. **The push** says which newest value goes to the page next, and when. **The level** is floating while iTerm2 is the active app, and normal, ordered just above its window, while another app is active or another iTerm2 window covers the Deck.
- **iTerm2's rules** are the library `ITerm2`, in `app/outside/iterm2/`. They are pure. A **window record** is one record of the system's window list as a value. The rules choose iTerm2's front window, and say whether a window is on screen and whether another iTerm2 window covers the Deck. The app reads the real list and hands the rules the records.
- **The proof** is the library `DeckProof`, in `app/deck/proof/`. It plays a recording of the Room through Kit into the Deck's page, in the Deck's host, and asks every card the questions of `questions.js`. **The kept flow**, `DeckProofTests`, draws the Deck's six recordings at four sizes, in light and dark. It holds each capture's count of "no" to **the budget**, `app/deck/proof/tests/budget.json`, which may only fall.
- **The session's limits** are the limits of the plan that a Claude Code session runs on, which Claude Code reads from the answers to its requests. **The session's week** is when the all-models week of those limits resets. In these two terms a session is a Claude Code session, and not the provider's short limit that a reading can hold. The hub tells the app the session's week of each post. `SessionWork`, in `app/accounts/`, reports the session's work on the accounts that week falls on to the Collector, and the pace in `app/collector/pace/` says when a reported account is asked. `qota usage` reads the week from `QOTA_SESSION_WEEK`.
- **The identity** is the app's bundle identifier: `net.c2coast.QotaFolio`, with `.dev` added for a development build. `AppIdentity` derives every name the app owns from it.
- **The link** is `~/.local/bin/qota`, which points at the `qota` inside the running app. The plugin runs `qota usage` and `qota socket` through it. The release identity remakes it at every launch, and a development build or a lane keeps none. `app/link/` holds it.
- **The stage** is the real app on a recording instead of the Mac. It reaches no network and no login Keychain. A Debug build runs it under **a lane**, an identity of its own such as `net.c2coast.QotaFolio.dev.verify`.
- **A fixture** is data in a `fixtures/` folder. **A fixture pair** is a provider's answer as it came, `<name>.raw.json`, beside what it must give, `<name>.reading.json`, which is worked out by hand. The header of `app/providers/tests/Expected.swift` says what a `.reading.json` holds.
- **A recording** is the app's world at one moment, in `recordings/usage/<name>/`. It holds the accounts, their history, the answer each request gets, and `says.txt`, what the panel says, which is worked out by hand. **A recording of the Room** is a stand-in session, in `recordings/room/<name>/`: `events.jsonl`, what the mod took, and `posts.jsonl`, what it posted.
- **A cast** is a stand-in session written as a script: a file `tools/standin-casts/<name>.py`. `tools/standin cast <name> --record recordings/room/<name>` plays it and makes the recording of the Room of the same name. `tools/standin-casts/README.md` says which rule of the cards each case is for.
- **The frozen record** is `kit/tests/fixtures/usage-history.json`: nine days of the owner's two accounts. **The prototype** and **the chart page** are the web prototypes that the Engine and the graph follow. Their answers on the record are frozen in the same folder, and nothing in this repository writes them.
- **A rule** is a node test in `checks/` that reads the source. **A wall** is a rule about one folder: the modules its Swift may import, and the calls it may not make. A new wall, or a new call a wall refuses, is a row in `checks/walls.mjs`. The walls of the providers' folders are derived from the folders, in `checks/walls-providers.mjs`. The walls of the Deck's folders and of iTerm2's are in `checks/walls-deck.mjs`. Any other new rule is a file `checks/<name>.test.mjs`. **A breach** prints as `file:line` and then the fix.
- **A hostless test** puts nothing on screen and leaves the login Keychain alone.

## The rules

`make check` runs every rule in `checks/`. Each line names the file that holds the rule.

- The Swift of each folder keeps to its wall. `walls.mjs` lists the walls, and `walls.test.mjs` checks them. For example, Kit and the pace read no clock, a provider sends no request, the Collector reaches the Mac only through `app/collector/system/`, and the stage reaches no network.
- The hub is transport: `app/hub/` imports only Darwin, Dispatch, Foundation and Kit, runs no program, sends no request to a server, reads no home folder and writes no store. It tells its host the session's week of each post it takes, and the newest deck of every session at each change of the Room: a post, a seat that ends, its own stop, and an ended agent that leaves after ten minutes, for which it keeps one timer. The Room's rules, its text and its decks are Kit's. The host, `app/hub/host/`, imports only Foundation, Hub, Kit and OSLog. Both are walls in `walls.mjs`.
- The plugin gives Claude two tools, `usage` and `room`, and one sentence at the end of Agent's description, which a `tool.describe` hook on Agent adds. It learns its session's limits at the session's start and at each `session.measure`, and its pane's focus at the start and at each `state.set` of the engine's `focus`, which Claude Code says from 2.1.333. It puts a `tool.call` hook only on its own two tools, hooks no event that Claude Code 2.1.332 does not know, reads no state but the engine's focus, writes no file, runs only a `qota` inside an app's bundle, and sends a request only to the app's socket, with a wait of 300 ms for a post: `plugin.test.mjs`, `plugin-limits.test.mjs` for the limits it learns, and `plugin-focus.test.mjs` for the focus.
- The mod replays each recording of the Room and gives each recorded post back: three levels of agents in `room.test.mjs`, a session with its limits in `room-limits.test.mjs`, and the Deck's six in `room-recordings.test.mjs`. Kit's tests read the same posts into values worked out by hand, so each recording is held from both sides. The mod's other expected values are worked out by hand from the stand-in's script or the cast.
- The Deck's page is a closed room. It makes markup only through nodes and `textContent`, runs no `eval`, makes no request, and writes no colour and no font size as a number. It reads them from `deck/tokens.css` and `deck/tokens.js`: `deck.test.mjs`. Each rule about fit is a pure function, held by a `deck-*.test.mjs`.
- The Deck's host draws the Deck's page and nothing else. It imports only AppKit, Foundation and WebKit, runs no program, sends no request, gives the page no door back into the app, loads only through `deck:`, opens no window and reads no home folder. Its row is in `walls-deck.mjs`, with the rows of its tests and of the proof.
- The window's rules and iTerm2's rules are pure. They import only Foundation, CoreGraphics for geometry, and each other's library, and read no clock, no window list, no screen, no mouse and no preferences. A clock is a `Duration` the caller gives. Both are walls in `walls-deck.mjs`.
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
- No capture of the kept flow answers "no" more often than the budget allows, and the Deck's page makes no request that the Deck's host refuses: `DeckProofTests`, in `make test`.

No check holds these rules, so keep them yourself:

- One push of twenty cards takes Kit 8 ms or less to make the cards and their JSON, and takes the Deck's page 8 ms or less to draw them, each at the 95th percentile. When the cards or how the page draws change, run `tools/replay cards-20 --perf`. It prints a `kit:` and a `page:` verdict, and its last line is `replay: pass` when both keep within 8 ms.
- A new rule arrives with the code that it fences. Show it red once: run `make check` on code that breaks the rule, and see the breach.
- Read an answer you copy from a provider before it becomes a fixture. A name, a token or an organization in it passes `privacy.test.mjs`.
- A test's expected value comes from the owner's data, a case worked out by hand, or the prototype. It never comes from the code that it tests.
- A new top-level folder adds its prefix to `.ci.toml` in the same pull request. If a rule reads the folder, its list has `node`.

## Proving a change

`make test`, the verify skill's `qfv build` and `qfv room`, and the tools all write `QotaFolio.xcodeproj`. Run only one of them at a time in a worktree.

1. Run `make check`. It takes about a second. Its last line starts with `check: pass` or `check: fail`.
2. If you changed Swift, run `make test`. It builds the app unsigned with its tools, and runs `KitTests`, `GraphTests`, `AppTests`, `HubTests`, `DeckHostTests`, `DeckProofTests`, `ITerm2Tests` and `DeckWindowTests`. It also runs every fixture pair, and holds every account's card to its recording's `says.txt`. It takes minutes. Its last line starts with `test: pass` or `test: fail`.
3. If you changed the forecast or its sentences, run `tools/forecast`. It prints every poll's verdict on the frozen record, and the score. `--at after-banked-reset` prints one moment as the app says it.
4. If you changed the graph, run `tools/forecast --draw after-banked-reset`. It writes a PNG and prints its path. Read the file. `--dark` and the other flags set the look.
5. If you changed a parser or a fixture, run `make test`. Then run `tools/capture <store> --replay` on a store that holds real answers, such as the installed app's, `~/Library/Application Support/net.c2coast.QotaFolio/history.sqlite`. The tool opens it to read only. Each line is `same`, or a difference that your change explains.
6. If you changed the Recorder or the migration, run `tools/migrate --from <folder> --into /tmp/<name>.sqlite` on a copy of version 1.0.0's files. Then run `tools/forecast --json` on the folder and on the store. The two print the same lines. Never point `tools/migrate` at the live files.
7. If you changed a design value, edit `design/tokens.json`, run `tools/gen`, and commit the source with every file it writes.
8. If you added a provider, copy the folder of a provider with the same kind of sign-in under the new name. Rename the provider in its files and types, and write its `provider.json`. Run `tools/gen`, which says what is wrong in a `provider.json`. Then run `make check` and `make test`, and add a recording.
9. If you changed what a person sees or does, prove it on the stage. Read `.claude/skills/verify-qotafolio/SKILL.md`, run its `bin/qfv launch <recording>`, and follow the recipe in the skill's `features/` for what you changed. A launch puts an item in the owner's menu bar, so ask him first. If what an account's card says changes, change the `says.txt` of each recording that shows it, by hand.
10. If you changed the Room, the hub, the mod, the session's week or the mark of an account in the `usage` text, run `make check`, and `make test` for the Swift. Then run the verify skill's `bin/qfv room`, and `bin/qfv room --build 2.1.332` for the oldest build in use. It launches no app, so it needs nobody's word. It takes about a minute, and its last line starts with `room: pass` or `room: fail`. Its recipe, and what it holds, are the skill's `features/room.md`.
11. If you changed the Deck's page, the cards, the Deck's host, the proof or a recording of the Room, run `make check` and `make test`. Then run `tools/replay <recording> --draw <width>x<height>`, and read the picture whose path it prints. Its last line starts with `replay: pass` or `replay: fail`. If you changed the cards or how the Deck's page draws, run `tools/replay cards-20 --perf` too. When the kept flow says that a capture answers "no" less often than its budget, lower the budget. To make a recording of the Room again, follow the head of `tools/standin`. Nothing appears on screen, so none of this needs anybody's word. The recipe is the skill's `features/deck.md`.

To build without tests, follow "Build from source" in `README.md`. The build needs no signing.
