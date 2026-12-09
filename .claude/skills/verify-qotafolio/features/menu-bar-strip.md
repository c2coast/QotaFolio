# Menu-bar batteries

The status item draws one battery per visible account, in the panel's order. Each battery shows how much of the week is left, or, by choice, the session, and a spent account says when it comes back. VoiceOver reads the whole strip as one sentence, which is also the item's accessibility label. With names hidden, each account is called by its provider.

## Sub-features

- `strip-batteries` draws one battery per visible account.
- `strip-sentence` speaks every account's session and week in one sentence, in panel order.
- `strip-states` speaks waiting and signed-out accounts, and an account whose newest asking failed, in words.
- `strip-empty` says no account is configured.
- `strip-session-picture` draws the batteries to the session instead of the week.
- `strip-hidden-names` replaces account names with their providers.

## How to get to it (user POV)

- Look at the menu bar.
- Hover the batteries for the tooltip, or move VoiceOver onto them.
- Choose Settings, General, Menu bar, `This session` or `This week`.
- Choose Settings, Privacy, `Hide account names`.

## Driving it with qfv

Preconditions:

- `"$Q" launch face`, or the recording a step names, and `"$Q" doctor` reports `"ok":true`.
- Each step that names another recording starts with `"$Q" clean`, because the stage refuses a store that another recording seeded.

- **Read the sentence.** Run `"$Q" ax find id=qotafolio.statusItem`. The role is `AXMenuBarItem`, and the help is `Open QotaFolio remaining quota`. The label starts `QotaFolio. Personal: 53 percent left this week, 62 percent this session. Attilus: 38 percent left this week.` and ends `Spare: 12 percent left this week, 0 percent this session.` Each account's words are Kit's `AccountNow.MenuBar`. `Attilus` has no session, so it reads the week alone.
- **Photograph the batteries.** Run `"$Q" shot strip id=qotafolio.statusItem --frame`. The PNG is the item's own rectangle with four batteries. The last one is the spent one.
- **Read the states.** Run `"$Q" clean && "$Q" launch states`, then `"$Q" ax find id=qotafolio.statusItem`. The label contains `Work has no reading yet.`, and `Spare: no reading at Thu 14:05.` followed by the reason on `Spare`'s card in `states/says.txt`. `Work` and `Spare` have never been read, so their batteries are the outline.
- **Read no reading.** Run `"$Q" clean && "$Q" launch failing`. The label contains `Attilus: 45 percent left this week, 29 percent this session, as of Thu 13:27.` followed by the `No reading at …` sentences of `Attilus`'s card in `failing/says.txt`. It also contains `Work: no reading at Thu 14:05.` followed by the reason on `Work`'s card. `Attilus`'s battery keeps its last fill, and `Work`'s is the outline. The tooltip's line for `Work` is `Work — no reading at …`.
- **Read the empty strip.** Run `"$Q" clean && "$Q" launch empty`. The `launch` output's `statusItem` is `QotaFolio. No accounts configured. Open QotaFolio to add one.`
- **Draw the session.** The week is the default. Run `"$Q" clean && "$Q" launch face QOTAFOLIO_UI_STRIP=session`, then `"$Q" shot strip-session id=qotafolio.statusItem --frame`. Compare it with the week's shot. Each account with a session is drawn to it, so its fill and colour differ. `Attilus` has no session and draws its week in both. `Spare` has 12 percent of its week left and its session spent, so it changes most: a hairline in the session shot.
- **Hide names.** Run `"$Q" clean && "$Q" launch face QOTAFOLIO_UI_HIDE_NAMES=1`. The label reads `QotaFolio. Anthropic account: 53 percent left this week, … ChatGPT account: …` and contains no account name.
- **Proof.** Keep the sentence before and after a change, from `"$Q" ax find id=qotafolio.statusItem`, and the strip PNGs.

## Gotchas

- The sentence names both the week and an open session, whichever one the batteries are drawn to. Only the picture proves `strip-session-picture`.
- On macOS 27 the system draws menu extras, so the item has no window of its own. A window shot fails, so use `--frame`.
- A `--frame` shot is a screen capture of that rectangle. If the menu bar is hidden or another menu is open over the item, the shot captures that instead. Look at the PNG.
- The order follows the panel. A reorder in the panel (`usage-panel.md`, `panel-reorder`) proves it.
- `QOTAFOLIO_UI_STRIP` is written as the person's choice into the lane's domain at the launch, and stays there until `"$Q" clean`.
