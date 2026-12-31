# QotaFolio verification map

This folder is the maintained source for verifying what a QotaFolio user can see and do. Read this index before you drive the app, then use the matching feature file as the recipe. Every command is `qfv`, from `../SKILL.md`, with `Q` set as that file shows. Six exceptions: [The Deck's page](./deck.md) runs `make test` and `tools/replay`, and needs neither the baseline build nor a launch; [The Deck on a pane](./deck-window.md) runs `qfv deck`, which starts its own app and window; [The Room](./room.md) and [Uninstall](./uninstall.md) launch no app; [Updates](./update.md) runs `qfv update`, which opens its own scratch copies; and [The Health list](./health.md)'s `qfv health` and [An estimate](./estimate.md)'s `qfv estimate` launch no app either.

## Baseline preconditions

- `"$Q" build` has run at the current source: `"$Q" doctor` shows `buildSource` equal to `currentSource`.
- `"$Q" launch <recording>` has started the lane's own instance on a recording of `recordings/usage/`, and `"$Q" doctor` reports `"ok":true`. `"$Q" list` names the recordings.
- The installed app keeps running throughout. `doctor` shows its pid as `releasedAppPid`. Nothing in this map touches it.
- Each recipe names the recording it needs. A recipe that needs a different recording starts with `"$Q" clean` and a new `launch`, because the stage refuses a store that another recording seeded.
- The words a recipe expects are the recording's `says.txt`, which `CardsTests` holds hostless. A recipe proves that the screen says them: `"$Q" says` compares the open panel's cards with it.

## Driving conventions

- Drive through `"$Q" ax …` against the lane's pid. Selectors are stable accessibility identifiers wherever the app has one. A recipe uses `label=` and `nth=` only where the app has none, and says so.
- An account's identifiers carry the id the stage gave it. `"$Q" id <account>` prints it, so a selector reads `"id=qotafolio.account.$("$Q" id Personal).summary"`.
- The panel closes when anyone clicks elsewhere. Open it and use it in one `&&` chain: `"$Q" ax press id=qotafolio.statusItem && "$Q" ax wait id=qotafolio.panel 5 && …`.
- Treat every command as literal. Keep quoted selectors and values unchanged.
- Never press `Copy code`, `Copy web address` or the Terminal row's `Copy`. They overwrite the owner's clipboard.
- A button that opens a page or a pane of System Settings opens it through the app's browser edge. On the stage that edge prints the address as a `QF_BROWSER` line and opens nothing, so press it and read `"$Q" log`.
- End every run with `"$Q" clean`.

## Proof and skip reporting

- Capture the action and the result: a `snap` before the press and one after, plus a `shot` of the result.
- UI proof is an accessibility snapshot (`<name>.ax.json`) and a PNG of the window that holds the element.
- `qota` proof is the transcript `qfv qota` writes: command, stdout, stderr and exit code.
- A change made in one surface is proven in a second surface: the panel's order in the strip's sentence and in `qota`.
- Name the feature file and the sub-feature ID with each artifact you report.
- A journey that cannot pass is reported as failing, with the command that showed it and the reason in that file's Gotchas. Never report a skipped entry point as verified through a different one.

## Feature entry contract

Each feature file starts with an H1 title and one paragraph about the user-visible behaviour. It then has exactly four H2 sections, in this order: `Sub-features`, `How to get to it (user POV)`, `Driving it with qfv` (which starts with `Preconditions:` and pairs each user action with a command and an observable result), and `Gotchas`. Keep implementation detail out. Name only user paths, stable handles, required state, commands and observable proof.

## Features

| Feature | Covers |
|---|---|
| [Usage panel](./usage-panel.md) | Opening the panel, account cards and their states, each poll said at once, card details, a card below the fold, compact cards by the menu and by the button, reorder, footer, reopen, Quit |
| [Menu-bar batteries](./menu-bar-strip.md) | A battery for each of the first five accounts, the spoken sentence and how many more it ends with, week or session |
| [qota command](./qota-cli.md) | `qota status` and `qota usage`, one text, `--version`, errors, agreement with the panel |
| [Add an account](./add-account.md) | The naming step, Cancel, the ChatGPT device-code step, an Anthropic sign-in to its end, the recovery advisory |
| [Settings](./settings.md) | Opening Settings, the tabs, strip and appearance choices, account visibility, the full list at twenty accounts |
| [Alerts](./alerts.md) | "A spent limit is back": one alert when a poll finds a spent limit back, shown once |
| [The Health list](./health.md) | `qota doctor` against a lane that is not running, and against the app's real hub with a stand-in Mac, with no app on screen: `qfv health` |
| [An estimate](./estimate.md) | What a laid-out body of work is likely to take, asked at the app's socket, read again by its number while the work runs, and set beside what the work took, with no app on screen: `qfv estimate` |
| [First steps and the Health tab](./first-steps.md) | The panel's first steps under the cards or the empty state, the cross that closes them for good, and Settings' Health tab with every line, each read through accessibility and held to words written by hand: `qfv steps`, on a launched lane |
| [The Room](./room.md) | `qota room` on real stand-in sessions three levels deep and a teammate, through the real hub, and `/deck` typed in a session, with no app on screen: `qfv room`. Through the link into the app's bundle, and a swap of the bundle under an open session: `qfv room --link` |
| [Uninstall](./uninstall.md) | Uninstall's table on a copy of the lane's app: every place made, removed and listed before and after, the bundle in the Trash, with no app on screen: `qfv uninstall` |
| [The Deck's page](./deck.md) | Every card of every recording asked its questions off screen, the failed card's reason, the time of a push: `make test` and `tools/replay` |
| [The Deck on a pane](./deck-window.md) | The Deck on a real iTerm2 session's agent rows, on screen: it lies on the rows through a move, a resize, a split, a change of tab, a font change and six agents, and keeps the window's behaviour: it follows, is covered with its window, leaves and returns with it, and never takes the keyboard: `qfv deck`, then `tools/replay --over-iterm`. The hide button and `/deck`, by the owner's own hand on the lane's app |
| [Updates](./update.md) | A scratch copy of the lane's build installs the next build by itself under the real Sparkle, with no window and no question, through its own quit, with its socket and a session's plugin following, and waits while its panel is open, on screen at the owner's word: `qfv update`. Its feed, signatures and the plugin's reload, with nothing on screen: `qfv update --dry` |

## Not covered by this map yet

- The panel shortcut ⌃⌥Q, the notification centre's own banner, Sparkle's own windows for a person who switched updates off, and the press of Uninstall QotaFolio… in Settings. Each needs synthetic keyboard input, the notification centre, the network, or real data. The table that it runs is in [Uninstall](./uninstall.md). The alert's words and its once-only rule are in [Alerts](./alerts.md).
- A setup issue, the card of an account whose sign-in vanished while the app ran. No launch starts in that world, because the launch's sweep marks a missing sign-in as needing a sign-in. `CardsTests` holds what the card says then.
