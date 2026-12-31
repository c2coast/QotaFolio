---
name: verify-qotafolio
description: Drive the real QotaFolio macOS menu-bar app and its `qota` command the way a user does, on the stage over a recording of invented accounts, and capture proof (accessibility snapshots, PNGs, qota transcripts). Use when a change alters what a person sees or does in the app, which is the panel, the menu-bar batteries, Settings, the add-account flow or `qota`, or when someone asks "does it work" about this app.
---

# Verify QotaFolio

QotaFolio is a menu-bar app. A user touches it in three places: the batteries in the menu bar, the panel that opens under them, and the Settings window. A fourth surface is `qota`, the command-line tool inside the app bundle. This skill builds a Debug copy of the app, starts it on the stage over a recording of invented accounts, drives it through the accessibility API, and keeps the evidence.

One command does all of it: `qfv`, in this skill's `bin/`. Every subcommand prints JSON, except `id`, `log` and `qota`, which print what they read, and `room`, `health`, `estimate`, `steps`, `uninstall`, `deck` and `update`, which print their checks. Start every session with:

```bash
Q="$(git rev-parse --show-toplevel)/.claude/skills/verify-qotafolio/bin/qfv"
"$Q" help
```

Read [features/README.md](features/README.md) next. It indexes the user-facing features and holds one recipe per feature.

## What shows on the owner's screen

The stage runs on the owner's own Mac, beside his work. Ask him before you run `qfv launch`.

- From `qfv launch` until `qfv clean`, the lane's item sits in his menu bar beside the installed app's.
- While it runs, the lane holds the panel shortcut ⌃⌥Q, the same keys the installed app uses. Its log shows `QF_HOTKEY register … status=0` from the launch on.
- On the stage the panel opens without taking the keyboard, as a person's does not, so what the owner types goes on to his own window. If he clicks the panel, it takes the keyboard as any window does: the log then holds a `QF_KEY_EVENT` line, Space and Return open and close a card, and that run is repeated. Nothing in `qfv` needs it: `qfv ax` presses, types and scrolls through accessibility.
- Every press that opens the panel, a menu or Settings shows that window on his screen. So does `qfv reopen`. So does `qfv steps`, which opens the panel and then Settings on his screen, and presses the first steps' cross.
- `qfv update` puts a second status item in his menu bar in each of its two passes, opens its panel by itself for about half a minute in the second, and for a second at each quit. It needs his word each time.
- `qfv deck` opens a new iTerm2 window with a session in it and the Deck on the session's agent rows, and for about two and a half minutes moves it, resizes it, splits it, opens a second tab, changes the session's font, covers it with Finder, minimizes it and restores it. The new window takes iTerm2's keyboard throughout. Run it only at the owner's word, and with nobody touching the keyboard or the mouse.

`build`, `list`, `doctor`, `help`, `log`, `room`, `health`, `estimate`, `uninstall` and `update --dry` show nothing, so run them at any time. `uninstall --access` shows nothing either, but it changes the owner's privacy settings, so run it only at his word. Keep runs short, and end every run with `qfv clean`.

## How lanes keep apart

- **One lane, one app identity.** `qfv` builds with `QOTAFOLIO_BUNDLE_ID=net.c2coast.QotaFolio.dev.verify`. `AppIdentity` (`kit/model/AppIdentity.swift`) derives every name the app owns from that identifier and the signing team: its App Group, its preferences domain, its Keychain service and its support folder. The installed app is `net.c2coast.QotaFolio`. A developer's own Debug build is `net.c2coast.QotaFolio.dev`. Neither is touched.
- **The lease is per identity.** It is a locked file in the lane's support folder, `~/Library/Application Support/net.c2coast.QotaFolio.dev.<lane>/single-instance.lock` (`app/lease/`). So the lane runs beside the installed app. A second start of the same lane does not run: it rings the first instance, which shows its panel, and exits. `qfv launch` refuses when the lane already runs.
- **A recording, not accounts.** `qfv launch <recording>` names a folder of `recordings/usage/` in `QOTAFOLIO_RECORDING`. A Debug build under a lane then runs the stage: the real wiring, `ProductionAppRuntime`, with the recording's player as its network, its sign-ins in memory as its Keychain, and its clock and zone at the recording's moment. A lane with no recording refuses to start and says why on stderr, so a bare start never reaches the network or the login Keychain. It refuses before it takes the lease, so it leaves nothing on the Mac. `"$Q" bare` shows it: after `"$Q" clean`, it starts the lane's build with no recording and prints `"exit":64`, the reason, and `"left":[]`. The heads of `app/stage/Stage.swift` and `app/stage/Recording.swift` say what the stage and a recording are.
- **The lane's first launch seeds its store.** The stage writes the recording's accounts and history into `history.sqlite` through the Recorder, writes its hidden accounts into the lane's preferences domain, and keeps the stage's clock in `stage.json` beside the store. Later launches and `qfv qota` run on both. The stage refuses a store that another recording seeded, so run `qfv clean` before you launch another recording.
- **A lane belongs to the Mac, not to the checkout.** The identity comes from `QFV_LANE` alone, and the recorded pid lives under each checkout's `.build/`. So two worktrees on the default lane are one app to macOS. In the second worktree, `qfv launch` fails: its app rings the first instance and exits. And `qfv clean` in one worktree removes the lease under the other.
- **Parallel lanes.** Give each worktree its own lane: set `QFV_LANE=<lower-case letters and digits>` on every `qfv` call. A lane has its own identity, build folder and evidence stream, and needs its own build (about 30 s cold).

## Launch

```bash
"$Q" build            # xcodegen, then a Debug build of the lane through axbuild; ~30 s cold, ~5 s warm
"$Q" list             # the recordings, from recordings/usage/
"$Q" launch face      # starts the stage on the `face` recording; prints pid, accounts, evidence folder, the strip's sentence
```

- Each recording is a folder of `recordings/usage/` with its `says.txt`, the words its cards and its batteries say once the launch has asked each account. `AppTests`' `CardsTests` holds every recording to its `says.txt`, so the words a recipe expects are proven before the screen shows them. `"$Q" says` holds the open panel to its cards' labels and values, and to the advisory.
- The recordings are `face` (four accounts with a week of history), `states` (last-known numbers, waiting, needs sign-in), `failing` (an account whose newest asking failed after a reading, and one that has never been read), `spent-back` (a spent session that the launch's poll finds back), `spent-signed-out` (two accounts that were used up when last read and whose sign-ins no longer work: at the recording's moment one's reset has passed), `week-used-up-in-tenths` (a week that is used up, whose whole percent still says 99), `credits-only` (an account with credits and no limit), `other-length` (an account whose only limit runs 30 days), `empty` (a first run, with the answers of both sign-ins), `recovery` (no account list, two saved sign-ins), `unreadable` (the list cannot be read, so the panel is the takeover), `mixed` (five accounts: a spent one, an answer that does not read, a lapsed sign-in and a limit of a kind the app does not know), `new-account` (one account connected a quarter of an hour ago), `hidden` (two accounts, one of them hidden in Settings), `two-accounts` (two Claude accounts in New York) and `twenty` (twenty accounts, the most the app holds: twenty accounts taken from the other London recordings under new names, one of them long, with a battery for the first five).
- Every recording is Thu 26 Nov 2026 at 14:05, in London except `two-accounts`, which is in New York. The lane's clock starts there at the lane's first launch and runs on, and the app runs in the recording's zone.
- `launch` refuses a name that is no recording, and lists the recordings.
- Extra `QOTAFOLIO_UI_*=value` arguments pass straight to the app, for example `"$Q" launch face QOTAFOLIO_UI_STRIP=session`. The header of `Sources/App/Composition/Stage/Photographer.swift` names every knob the stage takes: the appearance with its backdrop, what the batteries show, a Settings tab to open, and `QOTAFOLIO_UI_DECK=1`, which lets the lane show the Deck over iTerm2 (a lane shows none without it).
- **Ready means usable.** `launch` waits until the status item exists in the accessibility tree with its spoken sentence. It fails with the stage's own reason if the app exits, or with the log path if the item does not appear within 20 s.
- The `launch` JSON says `"store":"seeded"` on the lane's first launch and `"kept"` on a later one, and `accounts` maps each account's name to the id the stage gave it. The stage prints each id as `QF_ACCOUNT <name> <id>`, and each answer the player gives as `QF_PLAYED`.
- `build` prints `{"ok":…,"exit":…,"source":"<stamp>"}`. The stamp is a hash of every file the build reads, committed or not: each path that `.ci.toml` gives the `swift` stack. On failure, read the axbuild report it names, per the `axiom-build` skill.

## The Room

```bash
"$Q" room                    # the Room end to end on stand-in sessions; last line room: pass or room: fail
"$Q" room --build 2.1.332    # the same on another Claude Code build
"$Q" room --link             # every session through ~/.claude/skills/qotafolio into a copy of the lane's bundle, then a swap of the bundle
```

`room` launches no app. It runs the app's real hub at the lane's socket and Claude Code sessions on a stand-in model with the worktree's plugin and the lane's `qota`, and holds what `qota room` and the `room` tool answered, the week each post told the hub, the account the `usage` tool marks, the projection it gives for a launch, the decks the hub told the app of, with each session's focus, and each `/deck` typed in a session, with the sentence on its screen. It prints a line for each check, not JSON. [features/room.md](features/room.md) is its recipe.

With `--link`, each session gets the plugin as a person's Claude Code does once Connect is pressed, through the link into a copy of the lane's app, and a last session holds that an open session loads the new plugin by itself when the bundle is replaced, as an update replaces it.

## Uninstall

```bash
"$Q" uninstall               # Uninstall's table on a copy of the lane's app; last line uninstall: pass or uninstall: fail
"$Q" uninstall --access      # the same, and the lane's Accessibility entry reset: only at the owner's word
```

`uninstall` launches no app. It copies the lane's app into a scratch folder, makes every place the table removes, with Claude Code's link and data folder in a stand-in's scratch home, runs the copy's uninstall errand, and lists every place by the lane's identity before and after. It prints a line for each check, not JSON. [features/uninstall.md](features/uninstall.md) is its recipe.

## The Health list

```bash
"$Q" health                  # qota doctor end to end on a stand-in Mac, no app; last line health: pass or health: fail
```

`health` launches no app. It runs the lane's own `qota doctor` with no hub, which says that QotaFolio is not running and exits 2, then against `tools/hub --health`, the app's real hub with a stand-in Mac in place of the app's host, which prints every line, then with sessions at work on a week no account has and on a plan with no week, and last against a hub with no list. It prints a line for each check, not JSON. [features/health.md](features/health.md) is its recipe.

## An estimate

```bash
"$Q" estimate                # an estimate, its reading and its account through the app's hub and store, no app; last line estimate: pass or estimate: fail
```

`estimate` launches no app and builds no lane. It runs `tools/hub` on a new store, writes a made-up record into it, posts a session as the plugin does, and asks with `tools/estimate --hub` for the estimate of seven tickets, for its reading by its number, and for its account with the word that the work is over. It prints a line for each check, not JSON, and how long an answer takes on 3,000 runs. [features/estimate.md](features/estimate.md) is its recipe.

## First steps and the Health tab

```bash
"$Q" steps                   # ON SCREEN: the panel and Settings on the launched lane, read through accessibility; last line steps: pass or steps: fail
```

`steps` needs a lane launched on a first launch of `empty`, `face`, `states` or `mixed`. It opens the panel and Settings on the owner's screen, as a person does, and presses `Allow…` on the panes step, which asks the system's own question and opens System Settings, then `Connect Claude Code`, whose link it reads in the launch's scratch home, then the Health tab and the cross that closes the first steps. It holds the plate's rows, the Health tab's summary and rows, each label, value and button, to the words written by hand in `bin/qfv-steps`, and holds that the cross keeps the plate closed in the lane's preferences. It prints a line for each check, not JSON. [features/first-steps.md](features/first-steps.md) is its recipe.

## The Deck on a pane

```bash
"$Q" deck [recording]        # ON SCREEN: the Deck on a real iTerm2 session's agent rows; last line deck: pass or deck: fail
```

`deck` needs the owner's word and a Mac on which nobody may touch the keyboard or the mouse. It refuses a locked screen, a running lane and a Mac with no iTerm2. It opens one iTerm2 window, runs a stand-in session of the cast `deck-place` on the window's own terminal, and holds from outside the app, by the system's window list and by a second read of the pane through `tools/panes`, that the Deck lies on the agent rows as the window moves, is resized, splits, changes tab and font and gets six agents, and where it stands as the window is covered, minimized and restored. It also holds the app's CPU over a quiet minute and its reads of the panes. It prints a line for each check, not JSON. [features/deck-window.md](features/deck-window.md) is its recipe.

## Updates

```bash
"$Q" update --dry            # the feed, its signatures and the plugin's reload through the link, nothing on screen
"$Q" update                  # ON SCREEN: a scratch copy installs the next build by itself under the real Sparkle; last line update: pass, fail or not tried
```

`update` needs the owner's word each time. It runs on its own lane, `update`. A second status item appears in his menu bar in each of its two passes, and in the second its panel opens by itself for about half a minute; it never activates an app, types or moves a window. It makes two scratch copies of the lane's build under `/tmp`, N and N+1, each with a feed on 127.0.0.1, a throwaway key and `QOTAFOLIO_UPDATER=sparkle` in its `LSEnvironment`, signed again by the build's own identity, and opens N through LaunchServices. It holds the install, the quit, the socket, the plugin's reload in an open stand-in session, the Health line, and the gate with the panel open. It prints a line for each check, not JSON. [features/update.md](features/update.md) is its recipe. End with `QFV_LANE=update "$Q" clean`.

## Doctor

```bash
"$Q" doctor
```

Read-only. Run it first, and again whenever anything looks off. `"ok":true` with an empty `issues` means the lane is worth driving. It reports:

- `built`, `buildSource` against `currentSource`: a mismatch means the app under test is not the code in front of you. Run `qfv build`.
- `pid`, `recording`, `statusItem` (the strip's spoken sentence), `panelOpen`: whether the lane's own instance is up and answering.
- `permissions`: `accessibility` and `screenRecording` for the terminal app that runs `qfv` (macOS grants both to the app, not to the shell). Without Accessibility, `qfv ax`, `snap` and `shot` cannot read or press anything. Without Screen Recording, `shot` captures only the wallpaper. `doctor` reads both without asking for them. When one is missing, report it to the owner as a finding: which permission, for which terminal app, and what it unlocks. Never click through a permission dialog.
- `releasedAppPid`: the installed app, observed and never touched.
- `otherDebugInstances`: other QotaFolio builds on screen. They do not affect window shots or the tree, only `--frame` shots that cover the same pixels.

## Drive

The drive is the accessibility API, aimed at the lane's pid. `qfv ax press` performs AXPress, the action VoiceOver performs. It moves no pointer, posts no keyboard event and needs no window focus. The app's views carry stable identifiers (`AXIdentifiers.swift` and `SettingsAXIdentifiers.swift` in `app/views/accessibility/`), so selectors name what a user sees, not coordinates.

```bash
"$Q" ax press id=qotafolio.statusItem          # the user's click on the batteries
"$Q" ax wait  id=qotafolio.panel 5             # wait for the panel; prints waitedMs and its frame
"$Q" ax tree                                   # the whole tree: roles, ids, labels, values, frames
"$Q" ax find  'role=AXMenuItem&label=Quit'     # one element
"$Q" ax press "id=qotafolio.account.$("$Q" id Personal).summary"   # one account's card
"$Q" ax press 'role=AXRadioButton&label=Accounts'   # a Settings tab
"$Q" ax press 'role=AXCheckBox&label=Show Venture'   # one account's switch in Settings
"$Q" ax type  id=qotafolio.auth.nameField "Test account"    # type into a field, as dictation does
"$Q" ax scroll 'label=Points used this week'            # scroll the panel until the element shows whole
"$Q" says                                       # the open panel's cards against the recording's says.txt
"$Q" reopen                                    # a second process by path; it rings the running one and exits
```

- `qfv reopen` starts a second process of the lane's build, as a second copy of the app does. The second process rings the running one through the lease and exits. Finder, the Dock and Spotlight start no second process: they send the running app a reopen event, which `qfv` does not drive.
- Selectors: `id=` exact AXIdentifier, `role=` exact AXRole, `label=` case-insensitive substring of title, label, value, value description or help, `nth=` the k-th match in tree order. Join terms with `&` and quote the whole selector.
- `qfv ax type` focuses a field and puts the text at its selection, as dictation and Voice Control do, so the field's binding hears it as it hears a typist. It posts no key, so the panel needs no keyboard. `qfv ax set` writes an element's AXValue, which a SwiftUI field shows and its binding never hears.
- `qfv ax scroll` moves the scroll bar of the list that holds the element until the element shows whole. `AXScrollToVisible` on a panel element scrolls nothing. A press reaches an element below the fold without it; a `shot` does not.
- An element SwiftUI gives a value, such as the opened card's graph, carries it as `AXValueDescription`, which `qfv` prints as `valueDescription`.
- An account's identifiers carry its id in lower case. The stage makes each id from the recording's name and the account's, so it is the same at every launch of that recording. `qfv id <account>` prints it.
- **The panel is transient.** It closes when the owner clicks anywhere else, exactly as it does for a user. Chain the press that opens it and the steps that use it in one shell command with `&&`. If a step reports "no element matches", reopen the panel and repeat the chain.
- A menu opened with AXPress (the footer's More, a card's More) stays open until one of its items is pressed or the panel closes.
- Settings is an ordinary window. It opens beside the owner's windows without taking keyboard focus from them.
- The stage's stdout carries `QF_` lines: `QF_STAGE`, `QF_ACCOUNT`, `QF_PLAYED`, `QF_UNANSWERED`, `QF_BROWSER`, `QF_ALERT`, `QF_UPDATE_CHECK`, `QF_HOTKEY …`, and the photographer's `QF_PANEL_RESIZE …`, `QF_KEY_EVENT …` and `QF_MOUSE_EVENT …`, one for each key and each mouse button the app receives. `qfv` posts neither, so such a line is someone at the Mac. Read them with `"$Q" log`.

## Evidence

Each `qfv launch` creates a run folder `<repo>/.artifacts/verify/<date>-<time>-<lane>-<recording>/` and points `<repo>/.artifacts/verify/latest` at it. `.artifacts/` is ignored by git. Cleanup never deletes it.

```bash
"$Q" snap panel-open                          # <run>/panel-open.ax.json, the accessibility tree
"$Q" shot panel-open id=qotafolio.panel        # <run>/panel-open.png, the window that holds the element
"$Q" shot strip id=qotafolio.statusItem --frame   # <run>/strip.png, exactly the element's frame on screen
"$Q" qota status                               # <run>/qota-N.txt: command, stdout, stderr, exit code
```

The run folder also holds `launch.env` (the exact environment), `manifest.jsonl` (one line per artifact with the command that made it) and, after `qfv stop`, `app.log`.

Proof standards:

- Drive the user's path. Open the panel by pressing the status item. Quit with the panel's Quit, which `qfv quit` does.
- Capture the action and its result: a snapshot or shot before the press and after it, not only the final screen.
- Prove side effects on a second surface. A reorder in the panel shows in the strip's spoken order and in `qota`.
- The accessibility snapshot is the primary proof: it is text, it is exact, and it holds what VoiceOver reads. The PNG is for what a sighted user sees.
- A window shot (`shot` without `--frame`) shows only the lane's window, so nothing private from the owner's screen gets in. It draws the panel's Liquid Glass as a flat grey sheet, because the glass samples the screen behind the window. Content and layout are exact; the glass is not. For a picture of the glass, run `tools/views panel <recording> <folder>`, which shows nothing on screen. When the picture must be of the running app, use `--frame` on the panel, or the photographer's knobs (`QOTAFOLIO_UI_APPEARANCE=light|dark` puts a wallpaper backdrop over the whole screen for the run). A `--frame` shot captures every pixel in that rectangle, including other windows.
- **Motion.** `qfv` films nothing. macOS does, at up to 60 frames a second, of one rectangle. Take its x, y and width from the frame that `"$Q" ax find id=qotafolio.panel` prints, read before each film because it moves, and 704 for its height, the tallest the panel grows, since the frame grows as a card opens. Film on `twenty`, whose panel is that tall where the screen has 704 points between the menu bar and the Dock, with 6 more above the panel and 8 below it, and as tall as the room where it has fewer: under a shorter panel the rectangle holds a strip of the owner's own window. The recording starts with the command, so a press 1.5 s later shows about 1.5 s into the film. For a motion inside the open panel, check that the panel is open before and after the film. A film of its opening always holds what was behind it. Delete a film that caught anything private.

  ```bash
  (screencapture -v -V 5 -x -R <x>,<y>,<w>,<h> /tmp/<name>.mov &); sleep 1.5; "$Q" ax press <selector>; sleep 4   # the film ends before ffmpeg reads it
  ffmpeg -v error -y -ss 1.4 -t 0.5 -i /tmp/<name>.mov -vf "scale=204:-1,tile=10x3" -frames:v 1 /tmp/<name>.png   # one motion, frame by frame
  ```
- The status item has no window of its own on macOS 27: the system draws menu extras. Shoot it with `--frame`.
- A recording proves the real wiring over invented answers: the endpoint guard, the vault, the Collector, the parsers, the Recorder and every surface. It proves nothing about what a provider sends today, or about the login Keychain. The fixture pairs and `tools/capture --replay` prove the first. Nothing here touches the second.

## Cleanup

```bash
"$Q" clean
```

`clean` stops the lane's instance as `qfv stop` does: the user's Quit first, and a signal only when Quit cannot be reached. Then it removes what the run left on this Mac: the lane's support folder, with its lease, its store and the stage's clock, and the lane's preferences domain. It unregisters the lane's build from LaunchServices and deletes the lane's run state. It prints `left`, the places that are still there, which is empty when `ok` is `true`. It also prints the evidence folder, which stays, and the installed app's pid, which is still running.

- `qfv stop` only ends the instance, and keeps the lane's store and preferences for the next launch of the same recording. It tries the user's Quit first (cancelling an open add flow first). When Quit cannot be reached, it sends SIGTERM, then SIGKILL, to the recorded pid and to nothing else. `stoppedBy` says which.
- Run `clean` after every failed attempt too, so no instance holds the lane, the shortcut or a place in the menu bar.
- The build in `.build/verify/<lane>/` stays for the next run. Delete that folder to start cold.

## Helpers

- `bin/qfv` (bash, executable): every subcommand above. `"$Q" help` lists them with their arguments.
- `bin/qfv-ax.swift` (Swift, executable): the accessibility reader, presser, typist and scroller, and the comparison of the panel with `says.txt`. `qfv` compiles it into `.build/verify/tools/qfv-ax` when the source is newer, and passes the lane's pid. Call it through `qfv ax …`. Run directly it takes the pid first: `.build/verify/tools/qfv-ax find <pid> id=qotafolio.panel`.
- The build log and report: `.build/verify/<lane>/build.json` (axbuild's JSON) and the run folder it names.
- What the build wrote to stderr: `.build/verify/<lane>/build.stderr`.
