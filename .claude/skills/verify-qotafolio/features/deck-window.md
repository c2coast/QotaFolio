# The Deck over a window

When a Claude Code session in iTerm2 has agents, the Deck, a strip of one card for each agent, stands over the bottom right of that iTerm2 window. It follows the window when the window moves. It stands just above the window, and under any other app's window that covers it. It leaves with a minimized window and returns with it. It never takes the keyboard. `qfv deck` proves this on the real screen, from outside the app: it reads the system's window list, and the file in which the app reports what it holds. It needs the owner's word, because a new iTerm2 window opens on his screen and takes iTerm2's keyboard for about a minute.

## Sub-features

- `deck-appears` the Deck is on the window list within 1 s of the session's first agent.
- `deck-home` its frame is Home over the window: 0.67 of the window's width, 180 tall, 16 points in from the window's right edge and up from its bottom, each within 1 point.
- `deck-cards` its page reports three cards.
- `deck-follows` when the window moves by 70 right and 50 down, the Deck moves by the same, within 1 s.
- `deck-behind` while another app is active, the Deck is the window just above its iTerm2 window in the window list. When iTerm2 is active again it floats, or sits just above the window.
- `deck-minimize` a minimized window takes the Deck off the window list within 1 s, and a restored window brings it back within 1 s.
- `deck-ends` the Deck is gone within 1 s of the session's end.
- `deck-keyboard` the lane's app is never the frontmost app, and no Deck is ever the key window.
- `deck-owner` what `qfv deck` cannot hold: the owner's own drag, resize and double-click of the Deck, the drag of the iTerm2 window with its lag in frames, and the painted time. `tools/replay --over-iterm` holds them.

## How to get to it (user POV)

- Start a Claude Code session with QotaFolio's plugin in an iTerm2 window, and ask it for work that launches agents. The Deck appears over the window.
- Drag the iTerm2 window, switch to another app, minimize the window, and quit the session. The Deck follows the window, steps back behind another app, leaves and returns with the window, and leaves when the session ends.

## Driving it with qfv

Preconditions:

- The owner has said yes. Nothing may be typed for about a minute. The Mac is awake and its screen is unlocked, iTerm2 runs, and no instance of the lane runs. `qfv deck` refuses each of these with a line that starts `deck: fail`.
- One agent builds in the worktree at a time. `qfv deck` builds the lane when its build is stale, and a build writes `QotaFolio.xcodeproj`.
- The first run may show macOS's own question, whether the terminal may control iTerm2 and Finder. The owner answers Allow once.

Run these three, in this order, and each at the owner's word.

1. **`QFV_LANE=<lane> "$Q" deck`.** Its first line says that nobody must type. It starts the lane's app on a usage recording (`mixed` unless you name another), with `QOTAFOLIO_UI_DECK=1` and `QOTAFOLIO_UI_DECK_REPORT` set to a file in the evidence folder. It opens one iTerm2 window at a size it chooses, well inside the main screen's visible frame, and runs in it the cast `deck-hold` of `tools/standin-casts/`: three agents at work for about 40 s, headless, with the worktree's plugin and the lane's `qota`. It samples the window list and the frontmost app 20 times a second. At the first agent it checks the Deck's place and its three cards, moves the window by 70 and 50, activates Finder, activates iTerm2, minimizes the window and restores it, one after another, and then waits for the session to end. It prints a line for each of eleven checks, `ok` or `FAIL`, with what it saw. The last line starts with `deck: pass` or `deck: fail`. It takes about a minute.
2. **`tools/replay cards-3 --over-iterm 60`.** The owner's own hands for 60 s: drag, resize and double-click the Deck. Its last lines print the Deck's frame and kept place, and `replay: pass`, which is the one last line.
3. **`tools/replay cards-20 --over-iterm 25 --perf`.** It prints `paint: pass` when the push's work is within 8 ms at the 95th percentile. Then it plays a sound, Glass, and reads each display frame until a second sound, Funk. The owner drags the iTerm2 window by its title bar in between: the Deck is not the window, and a drag of the Deck is not tried. The tool prints where each press began, and then one of these: `follow: pass` or `follow: fail` when the window's frame changed while the mouse was down, with the Deck's lag in frames and its distance from its place 100 ms after the mouse went up; `follow: fail: no live bounds` when a press began in the title bar, the window ended elsewhere and the list gave no moving frame, which is the product's premise failing; and `follow: not tried` when no press began in the title bar, which is not a failure of the product, and then the last line is `replay: not tried` and the status is 3. `--frames` adds each frame that changed. The last line is `replay: pass` only when the paint passed and the following passed.

Write the tool's output to a file and read it as it grows: each line is written as it is printed, so "The Deck is over" is in the file while the Deck is over. `tools/replay --read-frames <file.json>` plays a file of frames through the same reading of a drag, with no screen.

What each check holds, and its words:

- **`the Deck appears within 1 s of the first agent`.** A Deck on the list before the first agent fails it. The first agent's time is the first `decks` line of the report in which a session has `cards` above 0. The Deck is the window that the lane app's process owns, at layer 0 or the floating layer 3, and that shows (alpha above 0, 50 points or more each way). The menu-bar item is at layer 25, so it is not the Deck.
- **`the Deck is at Home over its window`.** The window's bounds come from the window list, which has its origin at the top left. They are flipped to Cocoa points with the primary screen's height. Then x is the window's right edge minus 16 minus round(0.67 of its width), y is the window's bottom plus 16, the width is round(0.67 of the window's width), and the height is 180.
- **`the page reports three cards`.** Some `held` line of the report shows the Deck over the iTerm2 window, by that window's number, with `cards` 3.
- **`the Deck moves with the window …`.** The window moved by 70 and 50, and a sample within 1 s has both the window and the Deck moved by that, within 1 point. The time is counted from when AppleScript returned.
- **`with Finder active …` and `with iTerm2 active again …`.** In the first, a sample within 1 s has Finder frontmost and the Deck directly in front of its window in the window list, and it stays so for 1.5 s. In the second, iTerm2 is frontmost and the Deck floats or is directly in front of its window.
- **Minimize and restore.** The Deck and the window are both off the list, then both on it, each within 1 s of the AppleScript returning.
- **`the Deck is gone within 1 s of the session's end`.** The session's end is the first `decks` line after its agents that no longer has the session. The Deck is gone when no later sample has it, and a Deck that left before the session's end fails it.
- **`never the frontmost app` and `never the key window`.** Every sample is held to the first, from before the app starts, and every `held` line to `key` false. The steps bring iTerm2 and Finder forward on purpose, so the first holds only that the lane's app never comes forward. At the end the app that was in front at the start is brought back.

## Gotchas

- **The window's id.** The id of an iTerm2 window in AppleScript is an integer, and iTerm2's dictionary says it is for `screencapture -l`, so it is the window server's number. `qfv deck` checks that against the window list. When the id is not on the list, it takes the one new iTerm2 window as the window, and says so on its second line.
- **The new window takes iTerm2's keyboard.** The session is headless, so its focus is unknown, and it binds at its first agent to iTerm2's front window, as a session that says unknown does when no session that says its focus is bound there. That is the new window, and `qfv deck` activates iTerm2 once it has opened it. A key pressed in that minute goes to iTerm2.
- **What it closes.** Only the window it opened, by its id, and the session in it, by pid. It quits the lane's app as `qfv stop` does, and a quit from the status item opens the panel for an instant. It does this also when it is interrupted. Run `qfv clean` after it, as after every run, to remove the lane's store and preferences. It keeps the evidence: `verdict.txt`, `samples.jsonl`, `report.jsonl`, `osascript.log`, `steps.json` and `standin.txt`, in `.artifacts/verify/<run>/`.
- **The cast.** `cards-3` holds its longest agent for about 13 s, which is too short for six steps with a second of watching each. `deck-hold` is the same three agents, held for about 40 s. It has no recording.
- **A failed run on the window list.** A `FAIL` line says the frames, the frontmost apps and the places it saw. `samples.jsonl` holds every sample, and `report.jsonl` every line of the app.
- **The change of tab.** `qfv deck` has no tab step: its session is headless and says no focus, so a change of tab changes nothing it can see. The owner's hand holds it, with a real session in each tab.
- **What it cannot hold.** The Deck's look, the cursor, the glass over the terminal, the feel of a drag, and the owner's own hands. The second and third commands above hold those.
- **The selftest.** `/usr/bin/python3 -I .claude/skills/verify-qotafolio/bin/qfv-deck --selftest` runs the checks on lists written by hand and touches nothing of the Mac. Run it after any change to `qfv-deck`.
