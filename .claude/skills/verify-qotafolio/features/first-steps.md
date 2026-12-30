# First steps and the Health tab

The panel's first steps are a plate under the cards, or under the empty state's ask for a first account, that lists each step that sets QotaFolio up: add a first account, connect Claude Code, let QotaFolio read iTerm2's panes, and open QotaFolio at login. A step that is done leaves, and the cross closes the plate for good. Settings' Health tab keeps the whole Health list: the summary, which counts what waits and what stopped, then one row for each part, with its state, what is true and the button of its step. Both read the same lines, so what the panel asks and what Settings lists cannot differ. `qfv steps` reads both through accessibility on a launched lane and holds each text to the words written by hand in `bin/qfv-steps`. It also presses `Connect Claude Code` and holds the link that the press makes in the launch's scratch home.

## Sub-features

- `first-steps-plate` shows the plate on a first launch: its heading, its cross, and one row for each step, each with its part's name, what is true and its button.
- `first-steps-empty` puts the plate under the empty state, which asks for the first account itself, so the plate has no accounts row.
- `first-steps-cards` puts the plate under the cards when accounts are signed in, and leaves a broken sign-in to its card.
- `first-steps-press` presses `Allow…` on the panes step, which asks the system's own question and then opens the pane of System Settings, through the browser edge.
- `first-steps-connect` presses `Connect Claude Code`: the link `<scratch home>/.claude/skills/qotafolio` appears, the step leaves the plate, and Health says `Claude Code is connected to QotaFolio.`.
- `first-steps-close` closes the plate with its cross, keeps it closed in the lane's preferences, and keeps it closed when the panel opens again.
- `health-tab` opens Settings at its Health tab, second after General, with the summary and every line.
- `health-states` says each line's state aloud as `ok`, `needs you`, `broken` or `off`, and shows the button of a line that has a step.

## How to get to it (user POV)

- On a Mac where QotaFolio is new, click the batteries. The plate shows under the cards or the empty state.
- Click the cross, and the plate does not come back. Settings keeps the list.
- Click the batteries, choose More, then `Settings…`, then the Health tab.
- In a terminal, `qota doctor` prints the same lines (see [The Health list](./health.md)).

## Driving it with qfv

Preconditions:

- `QFV_LANE=<your lane>` on every call, and `"$Q" build` has run at the current source.
- Every `qfv launch` makes a fresh scratch Claude home, `<lane's run folder>/claude-home`, with an empty `.claude` folder in it and no link, and names it to the app as `QOTAFOLIO_CLAUDE_HOME`. The launch's `launch.env` holds that line. The owner's own `~/.claude` is never read or written.
- A first launch: `"$Q" clean` ran, so the lane's preferences hold no `panel.firstSteps.over.v1`. `qfv steps` fails at once, and says so, when it does.
- The recording is `empty` (no account), `face` (four accounts signed in, so the plate sits under cards and Health shows four `ok` accounts), `states` (`Spare` needs sign-in once the launch has asked) or `mixed` (`Family ChatGPT` needs sign-in at once, so Health shows one `broken` account and a button `Sign In…`). A broken account is a repair, which its card shows, so the plate never lists it: the Health tab does.

```bash
export QFV_LANE=<your lane>
Q="$(git rev-parse --show-toplevel)/.claude/skills/verify-qotafolio/bin/qfv"
"$Q" clean && "$Q" doctor                  # ok:true, an empty issues list, panelOpen:false
"$Q" launch empty                          # ON SCREEN: the lane's item joins the menu bar
"$Q" ax press id=qotafolio.statusItem && "$Q" ax wait id=qotafolio.firstSteps 10 && "$Q" shot first-steps-empty id=qotafolio.panel
"$Q" steps                                 # last line steps: pass or steps: fail
"$Q" shot health-tab-empty id=qotafolio.health.summary
"$Q" clean
```

Then the same for the accounts' side, each after the `clean` above, with the shot before `steps` and the Health shot after it:

```bash
"$Q" launch face  && "$Q" ax press id=qotafolio.statusItem && "$Q" ax wait id=qotafolio.firstSteps 10 && "$Q" shot first-steps-face id=qotafolio.panel && "$Q" steps && "$Q" shot health-tab-face id=qotafolio.health.summary; "$Q" clean
"$Q" launch mixed && "$Q" ax press id=qotafolio.statusItem && "$Q" ax wait id=qotafolio.firstSteps 10 ; "$Q" ax scroll id=qotafolio.firstSteps; "$Q" shot first-steps-mixed id=qotafolio.panel && "$Q" steps && "$Q" shot health-tab-mixed id=qotafolio.health.summary; "$Q" clean
```

- **What `qfv steps` does.** On the running lane it presses the batteries, waits for the plate, and reads the tree. It then presses `Allow…` on the panes step, if the plate has one, which asks the system's own question, and reads the log for one `QF_BROWSER` line that names `Privacy_Accessibility`. It presses the plate's `Connect Claude Code` and reads the link and the plate again (see **Connect** below). It opens Settings from the footer's More menu, presses the Health tab and reads the list. It presses `Allow…` on the panes step there too. When a step still waits, it opens the panel again, presses the cross, and reads that the plate leaves, that the preference `panel.firstSteps.over.v1` is `1`, that the plate stays gone when the panel is closed and opened again, and that Settings' list is unchanged.
- **What it holds.** The rows of the plate, in order, each with its label (the part's name), its value (what is true, then the step's words) and its button's title. Settings' six tabs in order, the Health tab selected, its summary, and every row with its label (`<name>, <state word>`), its value and its button, or the absence of one. That the plate lies under the cards or the ask. `empty` gives the plate `claudeCode` and, when the lane may not read panes, `panes`, until Connect is pressed. Health lists `accounts`, `claudeCode`, `deck`, `panes` and `sessions`, with no login line, because a lane has no login item. `deck` says `The Deck is off by default.` unless the launch said `QOTAFOLIO_UI_DECK=1`, and then `The Deck shows over iTerm2 by default.`
- **Connect.** Before the press, `<scratch home>/.claude` is there and `skills/qotafolio` is not. After the press it holds, within 4 s: that `<scratch home>/.claude/skills/qotafolio` is a symbolic link; that its destination ends with `.app/Contents/Resources/Plugin`, and its `.app` is the running pid's bundle (`ps -p <pid> -o comm=`); that the link reaches a folder; that the plate's Claude Code row has left while the other rows stand as written, and that the whole plate has left when no other step waits (the panes row is the only other step, and the Mac decides it). From the press on, the expected Health list carries the connected row: state `ok`, `Claude Code is connected to QotaFolio.`, no step words, no button, and the summary counts one step fewer (`Nothing waits for you.` when nothing else waits). When no step waits after the press, there is no cross to press, and the run reads only that the plate stays gone when the panel is opened again.
- **No scratch home.** A launch that names none has no Claude Code line: no row in Health, no step on the plate, and nothing to press. `qfv launch` always names one, so this is the case of a build run by hand.
- **The Mac's two facts.** Whether the lane's app may read iTerm2's panes is the Mac's: a lane started by `qfv` inherits the terminal's permission, so it may be allowed. The run reads which, and holds the exact words of that case: the panes row on the plate and the summary follow from it (`3 steps wait for you.` in `empty` when it may not, and `2 steps wait for you.` when it may). The pane of System Settings is named for this macOS, from `sw_vers`.
- **Proof.** The evidence folder is the second line of the output, in `.artifacts/verify/`. It holds `steps-verdict.txt`, which is the output, and the trees `panel-first-steps.ax.json`, `panel-connected.ax.json`, `health-tab.ax.json` and `panel-after-close.ax.json`.
- **Look at, by eye**, in the shots and, for the motion, on the screen: the plate's heading and cross beside the cards, with the cross's tip reading `Close the first steps. Settings keeps the whole list under Health.`; each step's words under its name, wrapped and not cut, with its button level with the first line; the Health glyphs, ink only and no hue, `ok` quieter than `needs you` and `broken`; the summary as the section's header; the footer line naming `qota doctor`; a step that leaves, on the card's spring, by its height and a dissolve together. Also in dark and in light, with `"$Q" launch empty QOTAFOLIO_UI_APPEARANCE=dark`, which puts a backdrop over the owner's whole screen, so ask him first.
- **Open Settings on the Health tab at launch.** `"$Q" launch empty QOTAFOLIO_UI_OPEN_SETTINGS=health` opens the window on that tab. `qfv steps` does not need it: it opens Settings as a person does.
- **Selftest, with no launch.** `/usr/bin/python3 -I .claude/skills/verify-qotafolio/bin/qfv-steps --selftest` runs the judges on trees written by hand, right and altered (a connected row passes, and the same tree still showing the button fails), and the link's judge on scratch folders, and prints `steps selftest: pass`.
- **Clean up.** `"$Q" clean` ends the lane, removes its support folder, its preferences and its run folder, which holds the scratch Claude home and the link in it, and prints `"ok":true` with an empty `left`. The evidence stays.

## Gotchas

- A launch puts the lane's item in the owner's menu bar, and `qfv steps` opens the panel and Settings on his screen. Ask him first, and end with `"$Q" clean`.
- `qfv steps` leaves the Settings window open and the panel open. Read the shots, then run `"$Q" clean`.
- `qfv steps` presses `Connect Claude Code`, and the press makes a real link, but only in the launch's scratch home. A launch holds no other Claude home, so the owner's `~/.claude` stays as it is. A second `steps` on the same launch fails its first check, as the first steps are then over: run `"$Q" clean` and launch again, which makes the scratch home afresh.
- Pressing `Allow…` asks macOS's own question for the lane, which may show its dialog on the owner's screen when the lane may not read panes: dismiss it with Deny, which changes nothing, since the lane's permission is the terminal's.
- `Turn On` for the Deck and `Add Account…` are not pressed: a lane's Deck stays off whatever is chosen, and the add flow is `add-account.md`'s.
- The first steps are over for good once the cross is pressed or once no first step is left, and the lane's preferences keep that, so a second `steps` on the same launch fails its first check. Run `"$Q" clean` and launch again.
- Account rows are named by their line id, `accounts.<id>`, with the account's own id, which the stage makes from the recording's name and the account's (`StageAccount`, in `app/stage/Lane.swift`), so two accounts of one name are two rows. `"$Q" id <account>` prints it. The label of an account row is `Account · <name>, <state>`.
- A label or a value that reads differently from the words written in `bin/qfv-steps` fails with the node as the tree gave it: `raw` there shows which of `label`, `title`, `value` or `valueDescription` the app filled. The run accepts the text in either of the two fields of each pair and holds the words exactly.
