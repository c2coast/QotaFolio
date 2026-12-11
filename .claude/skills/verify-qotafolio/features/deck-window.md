# The Deck on a pane

When a Claude Code session in iTerm2 has agents, the Deck, a strip of one card for each agent, lies on the session's own pane, over the times and tokens at the right end of Claude Code's agent rows, and leaves the names and the line the owner types on free. It stays there through a move, a resize, a split, a font change and more agents. It follows the window, stands just above it and under any other app's window that covers it, leaves with a minimized window and returns with it, leaves with a tab that is not selected, and never takes the keyboard. `qfv deck` proves this on the real screen, from outside the app: it reads the system's window list, the file in which the app reports what it holds, and a second way, `tools/panes`, which reads where the rows are in the pane. It needs the owner's word.

## What to tell the owner before it runs

- It takes about two and a half minutes: about 15 s to start the session, a quiet minute, about 45 s of steps, and about 10 s to end.
- A new iTerm2 window opens on the main screen and takes iTerm2's keyboard. In it a stand-in session runs, which spends no plan. The owner sees the window move, get smaller, split in two, get a second tab and come back to the first, change its font, go behind Finder, come forward, and leave and return as it is minimized and restored. The Deck is on its rows throughout, and three more agents join.
- Nobody may touch the keyboard or the mouse, or open or move any window, for the two and a half minutes. A key pressed goes to iTerm2.
- Nothing else of his iTerm2 is touched: no profile, no default, no setting, no other window. At the end it closes the window it opened and the shells it started in it, and brings back the app that was in front.

## Sub-features

- `deck-appears` the Deck is on the window list within 1 s of the session's first agent.
- `deck-pane` the app's held lines say the Deck is over a pane, and shown.
- `deck-cards` its page reports three cards, and later six.
- `deck-rows` at rest, and after each of the move, the resize, the six agents, the split, the change of tab and back, the font change and the restore, the Deck lies on the rows within 1 point.
- `deck-follows` when the window moves by 70 right and 50 down, the Deck moves by the same, within 1 s.
- `deck-tab` a new tab takes the Deck off the screen within 250 ms of AppleScript's return and keeps it off, and the return to the first tab brings it back within 1 s.
- `deck-behind` while another app is active, the Deck is the window just above its iTerm2 window in the window list. When iTerm2 is active again it floats, or sits just above the window.
- `deck-minimize` a minimized window takes the Deck off the window list within 1 s, and a restored window brings it back within 1 s.
- `deck-ends` the Deck is gone within 1 s of the session's end.
- `deck-keyboard` the lane's app is never the frontmost app, and no Deck is ever the key window.
- `deck-cpu` over a quiet minute, with the Deck showing and three agents streaming, the app's process takes under 1 percent of a core.
- `deck-reads` no pane is read while no Deck is held.
- `deck-capture` the pane's lines with six agents are kept, with no email address, id or home path.
- `deck-owner` what `qfv deck` cannot hold: the owner's own drag, resize and double-click of the Deck, the drag of the iTerm2 window with its lag in frames, and the painted time. `tools/replay --over-iterm` holds them.

## How to get to it (user POV)

- Start a Claude Code session with QotaFolio's plugin in an iTerm2 window, allow QotaFolio to read iTerm2's panes (Settings, General, Agents), and ask it for work that launches agents. The Deck lies over the times and tokens of the agent rows.
- Move, resize or split the window, change the font, add agents, change tab, switch to another app, minimize the window, and quit the session. The Deck keeps its place on the rows, leaves with the tab and returns with it, steps back behind another app, leaves and returns with the window, and leaves when the session ends.

## Driving it with qfv

Preconditions:

- The owner has said yes. The Mac is awake and its screen is unlocked, iTerm2 runs, and no instance of the lane runs. `qfv deck` refuses each of these with a line that starts `deck: fail`.
- The terminal that runs `qfv deck` is allowed in System Settings, Privacy & Security, Accessibility. The lane's app is the run's own child, so it holds that permission, and so does `tools/panes`. When the app's report says it may not read panes, or `tools/panes` is refused, the run stops at once with one line that says so.
- One agent builds in the worktree at a time. `qfv deck` builds the lane when its build is stale, and builds `tools/panes`, so that nothing builds while the run goes. A build writes `QotaFolio.xcodeproj`.
- The first run may show macOS's own question, whether the terminal may control iTerm2 and Finder. The owner answers Allow once.

Run these three, in this order, and each at the owner's word.

1. **`QFV_LANE=<lane> "$Q" deck`.** It starts the lane's app on a usage recording (`mixed` unless you name another) as its own child, with `QOTAFOLIO_UI_DECK=1` and `QOTAFOLIO_UI_DECK_REPORT` set to a file in the evidence folder. It opens one iTerm2 window, well inside the main screen's visible frame, and runs in it the cast `deck-place` of `tools/standin-casts/` with `tools/standin --tty`: on the window's own terminal, fullscreen, with the worktree's plugin and the lane's `qota`, from a scratch folder under /tmp. It samples the window list and the frontmost app 20 times a second. Then, one after another, and each followed by two reads of the pane 1.5 s and 2.1 s later:
   1. the quiet minute: 60 s with nothing done, and the app's CPU time from `ps` at its start and its end;
   2. the move by 70 and 50;
   3. the resize, 15 percent narrower and 12 percent shorter;
   4. the signal `go-six`: three agents become six, and `tools/panes --capture` keeps the pane's lines;
   5. the split: the session's pane splits vertically, with a plain shell (`bash --noprofile --norc`) in the new pane, which takes the focus; then the session's own pane takes it back;
   6. a new tab in the window, which takes the Deck off the screen, and 1.6 s later the first tab selected again;
   7. the font change: iTerm2's escape sequence `SetProfileProperty=Normal Font`, written to that one session's terminal, which sets the font of that session as it runs and no profile. It makes the cell larger, or smaller when it is already large;
   8. Finder activated, iTerm2 activated again, the window minimized and restored;
   9. the signal `go-end`: the agents end, then the session.

   It prints a line for each of 25 checks, `ok` or `FAIL`, with what it saw. The last line starts with `deck: pass` or `deck: fail`.
2. **`tools/replay cards-3 --over-iterm 60`.** The owner's own hands for 60 s: drag, resize and double-click the Deck. Its last lines print the Deck's frame and kept place, and `replay: pass`, which is the one last line.
3. **`tools/replay cards-20 --over-iterm 25 --perf`.** It prints `paint: pass` when the push's work is within 8 ms at the 95th percentile. Then it plays a sound, Glass, and reads each display frame until a second sound, Funk. The owner drags the iTerm2 window by its title bar in between: the Deck is not the window, and a drag of the Deck is not tried. The tool prints where each press began, and then one of these: `follow: pass` or `follow: fail` when the window's frame changed while the mouse was down, with the Deck's lag in frames and its distance from its place 100 ms after the mouse went up; `follow: fail: no live bounds` when a press began in the title bar, the window ended elsewhere and the list gave no moving frame, which is the product's premise failing; and `follow: not tried` when no press began in the title bar, which is not a failure of the product, and then the last line is `replay: not tried` and the status is 3. `--frames` adds each frame that changed. The last line is `replay: pass` only when the paint passed and the following passed.

Write the tool's output to a file and read it as it grows: each line is written as it is printed. `tools/replay --read-frames <file.json>` plays a file of frames through the same reading of a drag, with no screen.

What each check holds, and its words:

- **`the Deck appears within 1 s of the first agent`.** A Deck on the list before the first agent fails it. The first agent's time is the first `decks` line of the report in which a session has `cards` above 0. The Deck is the window that the lane app's process owns, at layer 0 or the floating layer 3, and that shows (alpha above 0, 50 points or more each way). The menu-bar item is at layer 25, so it is not the Deck.
- **`the Deck lies on its session's pane, and not on its window`.** Some `held` line for the iTerm2 window says `over` is `pane` and `shown` is true. The session says its focus because it runs on the window's own terminal, and the app reads iTerm2's focused pane when it does.
- **`the page reports three cards` and `… six cards`.** Some `held` line shows the Deck over the iTerm2 window, by that window's number, with `cards` 3, and later 6.
- **`… the Deck lies on the rows …`, eight of them.** A read of the pane by `tools/panes --rows --window x,y,w,h`, which keeps the one window with that frame within 2 points and prints, for each of its panes, the bounds, the first cell, the count of lines and `AgentRows` on the lines: the main row's line, the last row's, the prompt's rule's, the column where the names end and where the times begin. It prints no line's text. The pane that holds rows is the session's. The Deck's frame is the one in the window list sample at the read. It lies on the rows when its right edge is the pane's, its bottom is the last row's bottom, its top is at or above the main row's top, and its left edge is at or right of two cells past the longest name, each within 1 point. Two exceptions hold, in the order that `Home.frame` says the room gives way: the Deck may reach left over the names when no shape of its cards is both as narrow as the room right of the names and as short as the room from the rule to the last row, and it may cover the rule when no shape is as short as that. The shapes are the grid's, from `design/tokens.json`, at the card that still says its name, for the page's count of cards. The last of the two reads decides, and the first is named. Four of the checks hold that the step took effect, so that a step that changed nothing holds nothing: the resize changes the pane's size, the six make the rows longer and the page say six, the split leaves two panes, and the font change changes the cell.
- **`the Deck moves with the window …`.** The window moved by 70 and 50, and a sample within 1 s has both the window and the Deck moved by that, within 1 point. The time is counted from when AppleScript returned.
- **`a change of tab takes the Deck off the screen within 250 ms, and it stays off`.** The first sample after the step with no Deck is within 250 ms of AppleScript's return, and no Deck is on the list again before the return to the tab. **`the return to the tab brings the Deck back within 1 s`.** The first sample with a Deck after that step is within 1 s of its return.
- **`with Finder active …` and `with iTerm2 active again …`.** In the first, a sample within 1 s has Finder frontmost and the Deck directly in front of its window in the window list, and it stays so for 1.5 s. In the second, iTerm2 is frontmost and the Deck floats or is directly in front of its window.
- **Minimize and restore.** The Deck and the window are both off the list, then both on it, each within 1 s of the AppleScript returning.
- **`the Deck is gone within 1 s of the session's end`.** The session's end is the first `decks` line after its agents that no longer has the session. The Deck is gone when no later sample has it, and a Deck that left before the session's end fails it.
- **`never the frontmost app` and `never the key window`.** Every sample is held to the first, from before the app starts, and every `held` line to `key` false. The steps bring iTerm2 and Finder forward on purpose, so the first holds only that the lane's app never comes forward. At the end the app that was in front at the start is brought back.
- **`… the app takes under 1 percent of a core`.** The app's CPU seconds from `ps` at the start and the end of the minute, over the minute's length, which is at least 55 s. At least 95 percent of the minute's held lines show the Deck, shown, with three cards. The page's web process is another process and is not counted: read it in Activity Monitor when the answer matters.
- **`no pane is read while no Deck is held`.** Over each stretch of held lines with no Deck, from half a second after it began, `reads.panes` does not grow. At least one such stretch of a second is needed: the time before the first agent is one. `reads.focused` may grow at a focus post.
- **`the pane's lines with six agents were captured, with no home path`.** `tools/panes --capture` wrote the lines of the one pane that holds rows into `pane-lines.txt` in the evidence folder, and they hold no email address, id or home path (the patterns of `checks/privacy.test.mjs`).

## Gotchas

- **The session's focus.** The Deck lies on a pane only after the session has said its pane has the focus while iTerm2 is the active app, and the app has read iTerm2's focused pane. The session runs on the window's own terminal so that iTerm2 tells it. If iTerm2 tells a pane its focus only when it changes, the window, which has had the focus since it opened, would say nothing: then, when the Deck is not on its pane 6 s after the first agent, `qfv deck` activates Finder and iTerm2 once, and says so in its output. A run that says so shows what the product meets when a person opens a window and starts a session.
- **The window's id.** The id of an iTerm2 window in AppleScript is an integer, and iTerm2's dictionary says it is for `screencapture -l`, so it is the window server's number. `qfv deck` checks that against the window list. When the id is not on the list, it takes the one new iTerm2 window as the window, and says so on its second line.
- **The new window takes iTerm2's keyboard.** `qfv deck` activates iTerm2 once it has opened the window. A key pressed in that time goes to iTerm2.
- **The session runs on the window's terminal.** `tools/standin --tty` starts Claude Code on its own terminal, with the prompt as its first message, in the scratch environment of every stand-in: a scratch HOME, `DISABLE_AUTOUPDATER=1`, the pinned build by its full path, and `CLAUDE_CODE_NO_FLICKER=1` for the fullscreen rows. Its output goes to `standin.txt`, since the screen is the session's. The cast waits for two files in its folder, `go-six` and `go-end`, and each wait gives up after 100 s, so a run whose caller is gone ends.
- **What it closes.** Only the window it opened, by its id, the session in it, by pid, and the shells it opened in it, which it tells to `exit`. It quits the lane's app as `qfv stop` does, and a quit from the status item opens the panel for an instant. It does this also when it is interrupted. Run `qfv clean` after it, as after every run, to remove the lane's store and preferences. It keeps the evidence: `verdict.txt`, `samples.jsonl`, `report.jsonl`, `osascript.log`, `steps.json` (every step with its reads of the panes), `standin.txt` and `pane-lines.txt`, in `.artifacts/verify/<run>/`.
- **The capture.** `pane-lines.txt` says what the stand-in session says, in the shape of `app/deck/window/tests/fixtures/*.txt`. Read it. Then copy it into the fixtures under a name that says what it is, for example `cp .artifacts/verify/<run>/pane-lines.txt app/deck/window/tests/fixtures/agents-6-live.txt`, and run `make check`: `checks/privacy.test.mjs` must pass on it. The session runs from a folder under /tmp, so the path in its header is not a home path. A test of `AgentRows` that reads it takes its expected values from the lines worked out by hand.
- **What is left out.** Full screen: iTerm2's scripting dictionary has no way to enter it. The font change is not AppleScript either, because the dictionary has no font: it is iTerm2's escape sequence to the session's terminal, which sets the font of that session as it runs and no profile. No run has yet seen iTerm2 accept it, so the check holds the effect: when iTerm2 ignores the sequence, the check says `the font change left the cell as it was`, and the step is to be changed, not the Deck.
- **A failed run on the window list.** A `FAIL` line says the frames, the frontmost apps and the places it saw. `samples.jsonl` holds every sample, `report.jsonl` every line of the app, and `steps.json` every read of the panes.
- **What it cannot hold.** The Deck's look, the cursor, the glass over the terminal, the feel of a drag, and the owner's own hands. The second and third commands above hold those.
- **The selftest.** `/usr/bin/python3 -I .claude/skills/verify-qotafolio/bin/qfv-deck --selftest` runs the checks on worlds written by hand and touches nothing of the Mac: a good run, and a good run with one thing altered, with a pass and a fail for each check. Run it after any change to `qfv-deck`, `qfv-deck-judge.py` or `qfv-deck-selftest.py`.
