# Settings

The Settings window holds the user's choices in seven tabs: General (open at login, appearance, what the batteries show, the panel shortcut, the `qota` path, Uninstall QotaFolio), Accounts (order, visibility, add, per-account actions), Alerts, Privacy (hide names, hide them while the screen is shared), Updates and About. General also holds the switch "Show the Deck over iTerm2", in its section Agents. A choice takes effect at once in the panel and the menu bar.

## Sub-features

- `settings-open` opens Settings from the panel's footer.
- `settings-tabs` switches between the seven tabs. Health, second after General, is held by [First steps and the Health tab](./first-steps.md).
- `settings-strip-choice` chooses whether the batteries show the week or the session.
- `settings-appearance` chooses System, Light or Dark for QotaFolio's own windows.
- `settings-deck` turns the Deck's switch on and off.
- `settings-login` turns open-at-login on and off.
- `settings-reorder` moves an account up or down in the list, and so in the panel and the strip.
- `settings-hide-account` hides one account from the panel and the strip.
- `settings-hide-names` hides account names everywhere.

## How to get to it (user POV)

- Click the batteries, choose More in the footer, then `Settings…`.
- On a card with a setup issue, choose `Open Settings…`. No recording shows that card: see `usage-panel.md`.

## Driving it with qfv

Preconditions:

- `"$Q" launch face`, and `"$Q" doctor` reports `"ok":true`.

- **Open Settings.** Run `"$Q" ax press id=qotafolio.statusItem && "$Q" ax wait id=qotafolio.footer.more 5 && "$Q" ax press id=qotafolio.footer.more && "$Q" ax wait id=qotafolio.footer.settings 3 && "$Q" ax press id=qotafolio.footer.settings && "$Q" ax wait 'role=AXWindow&label=QotaFolio Settings' 5`. A window titled `QotaFolio Settings` appears; `"$Q" ax windows` shows it on layer 0.
- **Switch tabs.** Run `"$Q" ax press 'role=AXRadioButton&label=Accounts'`. In the toolbar's `AXTabGroup`, `Accounts` has value `1`; the content heading is `Accounts` and lists each account with `More actions for <name>`, a `Show account` switch, `Up` and `Down`. The other tabs are `General`, `Health`, `Alerts`, `Privacy`, `Updates`, `About`.
- **Batteries to the session.** The week is the default. On General run `"$Q" ax press 'role=AXRadioButton&label=This session'`. That radio's value is `1` and `This week` is `0` in `qotafolio.settings.stripShows`, and a `--frame` shot of the strip draws each account with a session to it.
- **The Deck's switch.** On General run `"$Q" ax press id=qotafolio.settings.deck`. Its value goes from `1` to `0`. A lane shows no Deck unless it is launched with `QOTAFOLIO_UI_DECK=1`. The switch's value is the owner's choice, and the lane's leave is apart from it.
- **Appearance.** On General run `"$Q" ax press 'role=AXRadioButton&label=Dark'`. In `qotafolio.settings.appearance`, `Dark` has value `1`; a shot of the window shows it dark.
- **Open at login.** On General run `"$Q" ax press id=qotafolio.settings.launchAtLogin`. Its value goes from `0` to `1`. The stage's login item is a stand-in, so nothing is registered with macOS.
- **Move an account up.** On Accounts run `"$Q" ax press 'role=AXButton&label=Up&nth=2'`. The second account moves first, and `"$Q" ax find id=qotafolio.statusItem` speaks it first: in `face`, the sentence starts `QotaFolio. Attilus:`.
- **Hide an account.** On Accounts run `"$Q" ax press 'role=AXCheckBox&label=Show account&nth=2'`. The switch turns off, and `Personal`, second after the move above, leaves the strip's sentence and the panel. If the switch stays on, see Gotchas.
- **Hide names.** On Privacy run `"$Q" ax press id=qotafolio.settings.privacy.hideNames`, then `"$Q" ax find id=qotafolio.statusItem`. The checkbox value flips, and the strip's sentence switches between account names and `Anthropic account` / `ChatGPT account`. `"$Q" launch face QOTAFOLIO_UI_HIDE_NAMES=1 QOTAFOLIO_UI_OPEN_SETTINGS=privacy` starts with names hidden and this tab open.
- **Proof.** `"$Q" snap settings-<tab>` and `"$Q" shot settings-<tab> 'role=AXWindow&label=QotaFolio Settings'` for each tab you change, before and after. For how a tab looks, `tools/views settings <recording> <folder>` needs no launch.

## Gotchas

- In earlier runs, AXPress on the second `Show account` switch reported success, but the switch stayed on (value `1`, and the window shot showed it on), and the strip still spoke every account. The `Open QotaFolio at login` switch on General is the same control style and does flip under AXPress, so the harness can drive switches. If the row still does not flip, report `settings-hide-account` as failing, and check it with VoiceOver and with a pointer before you call it a product defect.
- The `Show account`, `Up` and `Down` controls carry no per-account identifier. Select them with `label=` and `nth=` in list order, which is the account order.
- macOS 27 exposes the tab bar as `AXToolbar` › `AXTabGroup` › `AXRadioButton`. Older code that looks for an `AXRadioGroup` of tabs finds nothing.
- Settings is an ordinary window. It can sit behind the owner's windows; a window shot still captures it whole.
- Do not press `Uninstall QotaFolio…` (`qotafolio.settings.uninstall`), the shortcut recorder or the Terminal row's `Copy`. The first deletes the lane's store, its preferences and its sign-ins, moves the lane's app to the Trash, and ends the run. The second listens for keys. The third replaces the owner's clipboard.
- Choices live in the lane's own preferences domain, as a person's live in the app's. They stay across a `qfv stop` and a new launch, and `"$Q" clean` removes them.
