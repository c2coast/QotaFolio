# Settings

The Settings window holds the user's choices in six tabs: General (open at login, appearance, what the batteries show, the panel shortcut, the `qota` path, Uninstall QotaFolio), Health, Accounts (order, visibility, add, per-account actions), Alerts, Updates and About. General also holds the switch "Show the Deck over iTerm2", in its section Agents, which is the default for every Claude Code session. A choice takes effect at once in the panel and the menu bar.

## Sub-features

- `settings-open` opens Settings from the panel's footer.
- `settings-tabs` switches between the six tabs. Health, second after General, is held by [First steps and the Health tab](./first-steps.md).
- `settings-strip-choice` chooses whether the batteries show the week or the session.
- `settings-appearance` chooses System, Light or Dark for QotaFolio's own windows.
- `settings-deck` turns the default of the Deck's switch on and off.
- `settings-login` turns open-at-login on and off.
- `settings-reorder` moves an account up or down in the list by its arrows, or to the top by Move to Top in the row's More menu, and so in the panel and the strip.
- `settings-hide-account` hides one account from the panel and the strip.
- `settings-remove` asks before it removes an account, and neither Return nor the keypad's Enter confirms it.
- `settings-full` says under Add Account… why it is off, while the app holds twenty accounts.

## How to get to it (user POV)

- Click the batteries, choose More in the footer, then `Settings…`.
- On a card with a setup issue, choose `Open Settings…`. No recording shows that card: see `usage-panel.md`.

## Driving it with qfv

Preconditions:

- `"$Q" launch face`, and `"$Q" doctor` reports `"ok":true`.

- **Open Settings.** Run `"$Q" ax press id=qotafolio.statusItem && "$Q" ax wait id=qotafolio.footer.more 5 && "$Q" ax press id=qotafolio.footer.more && "$Q" ax wait id=qotafolio.footer.settings 3 && "$Q" ax press id=qotafolio.footer.settings && "$Q" ax wait 'role=AXWindow&label=QotaFolio Settings' 5`. A window titled `QotaFolio Settings` appears; `"$Q" ax windows` shows it on layer 0.
- **Switch tabs.** Run `"$Q" ax press 'role=AXRadioButton&label=Accounts'`. In the toolbar's `AXTabGroup`, `Accounts` has value `1`; the content heading is `Accounts` and lists each account with `More actions for <name>`, a `Show <name>` switch, `Move <name> up` and `Move <name> down`. The other tabs are `General`, `Health`, `Alerts`, `Updates`, `About`.
- **Batteries to the session.** The week is the default. On General run `"$Q" ax press 'role=AXRadioButton&label=This session'`. That radio's value is `1` and `This week` is `0` in `qotafolio.settings.stripShows`, and a `--frame` shot of the strip draws each account with a session to it.
- **The Deck's switch.** On General run `"$Q" ax press id=qotafolio.settings.deck`. Its value goes from `1` to `0`. A lane shows no Deck unless it is launched with `QOTAFOLIO_UI_DECK=1`. The switch's value is the owner's choice, and the lane's leave is apart from it. `/deck` typed in a session, and the hide button on a Deck, turn that session against it: [room.md](./room.md) holds the word, and [deck-window.md](./deck-window.md) the Deck.
- **Appearance.** On General run `"$Q" ax press 'role=AXRadioButton&label=Dark'`. In `qotafolio.settings.appearance`, `Dark` has value `1`; a shot of the window shows it dark.
- **Open at login.** On General run `"$Q" ax press id=qotafolio.settings.launchAtLogin`. Its value goes from `0` to `1`. The stage's login item is a stand-in, so nothing is registered with macOS.
- **Move an account up.** On Accounts run `"$Q" ax press 'role=AXButton&label=Move Venture up'`. The second account moves first, and `"$Q" ax find id=qotafolio.statusItem` speaks it first: in `face`, the sentence starts `QotaFolio. Venture:`.
- **Hide an account.** On Accounts run `"$Q" ax press 'role=AXCheckBox&label=Show Personal'`. The switch turns off, and `Personal`, second after the move above, leaves the strip's sentence and the panel. If the switch stays on, see Gotchas.
- **Ask to remove an account, and answer with the keyboard.** `qfv` posts no key, so a person does this, at the owner's word. On Accounts he clicks `More actions for Personal`, then Remove Account. A dialog of macOS's asks `Remove Personal?`. He presses Return, and then the keypad's Enter. The dialog stays. He presses Escape: the dialog goes, and the list still holds `Personal`.
- **A full list.** First with `face`, while Settings shows Accounts, run `"$Q" ax find id=qotafolio.settings.accounts.addAccount && "$Q" ax find id=qotafolio.settings.accounts.full`. The button is found, and the second command prints `no element matches`, because the list has room. Then run `"$Q" clean && "$Q" launch twenty`, open Settings as in the first step, press Accounts, and run the same two commands. The button is disabled, and under it the text says `QotaFolio holds 20 accounts. Remove one before you add another.` The button's help says the same.
- **Proof.** `"$Q" snap settings-<tab>` and `"$Q" shot settings-<tab> 'role=AXWindow&label=QotaFolio Settings'` for each tab you change, before and after. For how a tab looks, `tools/views settings <recording> <folder>` needs no launch.

## Gotchas

- In earlier runs, AXPress on the second account's `Show` switch reported success, but the switch stayed on (value `1`, and the window shot showed it on), and the strip still spoke every account. The `Open QotaFolio at login` switch on General is the same control style and does flip under AXPress, so the harness can drive switches. If the row still does not flip, report `settings-hide-account` as failing, and check it with VoiceOver and with a pointer before you call it a product defect.
- An account's switch and its two arrows carry no identifier of their own. Select them by `label=`, which names the account.
- macOS 27 exposes the tab bar as `AXToolbar` › `AXTabGroup` › `AXRadioButton`. Older code that looks for an `AXRadioGroup` of tabs finds nothing.
- Settings is an ordinary window. It can sit behind the owner's windows; a window shot still captures it whole.
- Do not press `Uninstall QotaFolio…` (`qotafolio.settings.uninstall`), the shortcut recorder or the Terminal row's `Copy`. The first deletes the lane's store, its preferences and its sign-ins, moves the lane's app to the Trash, and ends the run. The second listens for keys. The third replaces the owner's clipboard.
- Choices live in the lane's own preferences domain, as a person's live in the app's. They stay across a `qfv stop` and a new launch, and `"$Q" clean` removes them.
