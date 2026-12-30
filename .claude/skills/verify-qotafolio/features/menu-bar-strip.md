# Menu-bar batteries

The status item draws a battery for each of the first five visible accounts, in the panel's order. Each battery shows how much of the week is left, or, by choice, the session, and a spent account says when it comes back. VoiceOver reads the whole strip as one sentence, which is also the item's accessibility label. With more than five accounts the sentence and the tooltip end with how many more are in the panel.

## Sub-features

- `strip-batteries` draws a battery for each of the first five visible accounts.
- `strip-sentence` speaks the session and week of each account with a battery in one sentence, in panel order.
- `strip-more` ends the sentence and the tooltip with how many more accounts are in the panel, past the fifth.
- `strip-states` speaks waiting and signed-out accounts, and an account whose newest asking failed, in words.
- `strip-empty` says no account is configured.
- `strip-session-picture` draws the batteries to the session instead of the week.

## How to get to it (user POV)

- Look at the menu bar.
- Hover the batteries for the tooltip, or move VoiceOver onto them.
- Choose Settings, General, Menu bar, `This session` or `This week`.

## Driving it with qfv

Preconditions:

- `"$Q" launch face`, or the recording a step names, and `"$Q" doctor` reports `"ok":true`.
- Each step that names another recording starts with `"$Q" clean`, because the stage refuses a store that another recording seeded.

- **Read the sentence.** Run `"$Q" ax find id=qotafolio.statusItem`. The role is `AXMenuBarItem`, and the help is `Open QotaFolio remaining quota`. The label starts `QotaFolio. Personal: 53 percent left this week, 62 percent this session. Startup: 38 percent left this week.` and ends `Spare: 12 percent left this week, 0 percent this session.` Each account's words are Kit's `AccountNow.MenuBar`. `Startup` has no session, so it reads the week alone.
- **Photograph the batteries.** Run `"$Q" shot strip id=qotafolio.statusItem --frame`. The PNG is the item's own rectangle with four batteries. The last one is the spent one.
- **Read the states.** Run `"$Q" clean && "$Q" launch states`, then `"$Q" ax find id=qotafolio.statusItem`. The label contains `Work: waiting for its first reading.` and `Spare: needs sign-in.`, the `aloud:` lines of `states/says.txt`. `Work` and `Spare` have never been read, so their batteries are the outline. An account that needs a sign-in is the outline though it was read, as `Family ChatGPT` in `mixed`.
- **Read no reading.** Run `"$Q" clean && "$Q" launch failing`. The label contains `Startup: 45 percent left this week, 29 percent this session, as of Thu 13:27.` followed by the `No reading at …` sentences of `Startup`'s card in `failing/says.txt`. It also contains `Work: no reading at Thu 14:05.` followed by the reason on `Work`'s card. `Startup`'s battery keeps its last fill, and `Work`'s is the outline. The tooltip's line for `Work` is `Work — no reading at …`.
- **Read past the fifth.** Run `"$Q" clean && "$Q" launch twenty`, then `"$Q" ax find id=qotafolio.statusItem` and `"$Q" shot strip-twenty id=qotafolio.statusItem --frame`. The label names `Personal`, `Work`, the long name, `Weekend` and `Research`, and ends `15 more accounts are in the panel.`, the unindented `aloud:` line of `twenty/says.txt`. The item's frame is 130 points wide, and the PNG shows five batteries. `"$Q" says`, with the panel open, still compares all twenty cards.
- **Read the empty strip.** Run `"$Q" clean && "$Q" launch empty`. The `launch` output's `statusItem` is `QotaFolio. No accounts configured. Open QotaFolio to add one.`
- **Draw the session.** The week is the default. Run `"$Q" clean && "$Q" launch face QOTAFOLIO_UI_STRIP=session`, then `"$Q" shot strip-session id=qotafolio.statusItem --frame`. Compare it with the week's shot. Each account with a session is drawn to it, so its fill and colour differ. `Startup` has no session and draws its week in both. `Spare` has 12 percent of its week left and its session spent, so it changes most: a hairline in the session shot.
- **Proof.** Keep the sentence before and after a change, from `"$Q" ax find id=qotafolio.statusItem`, and the strip PNGs.

## Gotchas

- The sentence names both the week and an open session, whichever one the batteries are drawn to. Only the picture proves `strip-session-picture`.
- On macOS 27 the system draws menu extras, so the item has no window of its own. A window shot fails, so use `--frame`.
- A `--frame` shot is a screen capture of that rectangle. If the menu bar is hidden or another menu is open over the item, the shot captures that instead. Look at the PNG.
- The order follows the panel. A reorder in the panel (`usage-panel.md`, `panel-reorder`) proves it.
- `QOTAFOLIO_UI_STRIP` is written as the person's choice into the lane's domain at the launch, and stays there until `"$Q" clean`.
