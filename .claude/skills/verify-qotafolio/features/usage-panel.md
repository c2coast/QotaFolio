# Usage panel

The panel opens under the menu-bar batteries and shows one card per visible account: the provider's mark, the name with the plan beside it when the provider names one, each limit on one line with its percentage used, its bar and its reset with its day, and under the week and the model's week whether it lasts, and a state line when the account is stale, waiting or signed out. When the newest asking brought no reading, the state line is Kit's sentence, "No reading at <day> <time>. <Reason>.", under the last reading or alone. A card opens to show the account's week as a graph with what the forecast says under it, and what the record shows when it shows something a number alone would not, then its plan and spend. The footer adds an account and holds Refresh, Compact Cards, Settings and Quit. Compact Cards makes each closed card one line, with one limit's bar and percentage used, the spent one of a used-up account and else the first, and an opened card is the same in both.

## Sub-features

- `panel-open` opens the panel from the menu-bar batteries.
- `panel-cards` shows one card per account, with a spoken summary of every limit.
- `panel-states` shows last-known numbers, a waiting account and a signed-out account, each with its own action.
- `panel-no-reading` says why an account's newest asking brought no reading: with its last reading and its time kept, or alone.
- `panel-fresh` says each poll's answer as soon as the store holds it: the launch's, and a later one.
- `panel-details` opens a card to show the week's graph and its sentences, then its plan and its extra usage or credits.
- `panel-compact` makes every closed card one line, and back, from the footer's More menu.
- `panel-reorder` moves an account up, down or to the top from the card's More menu.
- `panel-footer` offers Add Account and a More menu with Refresh Now, Compact Cards, Settings and Quit.
- `panel-reopen` shows the panel when a second copy of the app starts while the first runs.
- `panel-quit` quits the app from the footer.

## How to get to it (user POV)

- Click the batteries in the menu bar.
- Open a second copy of the same build while the first runs. It shows the first copy's panel and quits.
- Open QotaFolio again from Finder, Spotlight or the Dock while it runs (not driven here; see Gotchas).
- Press the panel shortcut, ⌃⌥Q by default (not driven here; see Gotchas).

## Driving it with qfv

Preconditions:

- `"$Q" launch face` for four accounts, `"$Q" launch states` for `panel-states`, `"$Q" launch failing` for `panel-no-reading` and a later poll, or `"$Q" launch mixed` for a card below the fold. Run `"$Q" clean` before you launch another recording.
- `"$Q" doctor` reports `"ok":true` and `"panelOpen":false`.

`face`, `states` and `failing` are Thu 26 Nov 2026 at 14:05 in London, and the lane's clock runs on from there. What each card says, its spoken label and value, is the recording's `recordings/usage/<name>/says.txt`. `CardsTests` holds it hostless, and `"$Q" says` holds the screen to it. This recipe does not repeat it: it says what to press, what to look at, and what a picture must show.

- **Open the panel.** Click the batteries. Run `"$Q" snap before-open && "$Q" ax press id=qotafolio.statusItem && "$Q" ax wait id=qotafolio.panel 5`. The wait prints `"ok":true` and the panel's frame under the batteries.
- **Read the cards within ten seconds of the launch.** Run `"$Q" says`. It prints `"ok":true` when every card's spoken label and value equal the recording's `says.txt`, and otherwise each card that differs, with what it said and what `says.txt` says. The launch's answers land within a second, so a card that still says the recording's history here fails `panel-fresh`.
- **Read the cards.** Run `"$Q" snap panel-open && "$Q" shot panel-open id=qotafolio.panel`. In `face`, `qotafolio.accounts.list` holds one `AXButton` for each card of `says.txt`, in its order, with ids `qotafolio.account.<id>.summary`, where `"$Q" id Personal` prints the id. `Spare`'s header says `Back at Thu 14:52`. The PNG shows four cards, each limit on one line, with its bar and its reset with its day, and under it the verdict when the forecast speaks. The bars of one card are of one length.
- **See every state.** With `states`, run the same chain and `"$Q" says`. Beyond what `says` compares, `Spare` has a `Sign In…` button, `qotafolio.account.<id>.reauthenticate`, beside its sentence. `Attilus`'s header says the card's `note:` line, `As of Thu 13:13`, and its week row shows no reset.
- **See no reading.** With `failing`, run the same chain and `"$Q" says`. Beyond what `says` compares, `Attilus` keeps its two rows, and its header says the card's `note:` line, `As of Thu 13:27`. `Work` has no rows and no plan, and a `Retry` button, `qotafolio.account.<id>.retry`, sits beside its sentence. A sentence wraps to two lines, and nothing is cut.
- **Read a later poll.** With `failing`, three minutes or more after the launch, close the panel by pressing the batteries, then open it again: opening asks each account whose wait has passed, and `Work`'s has. Run `W=$("$Q" id Work) && "$Q" ax press id=qotafolio.statusItem && sleep 1 && "$Q" ax find "id=qotafolio.account.$W.summary"`. The value is `Work`'s sentence in `says.txt` with `Thu 14:08` in place of `Thu 14:05`: the minute of the new asking, a second after the open and well before the next minute. `"$Q" log` holds `QF_PLAYED Work openai.usage #2 cannotConnectToHost`.
- **Open a card.** Click a card. Run `"$Q" ax press "id=qotafolio.account.$("$Q" id Personal).summary" && sleep 1 && "$Q" snap card-open`. The card shows the Ceiling graph of the week under the caption `Points used this week · to Fri 13:00`, and the forecast's sentence under the graph, with the record's sentence after it when the week shows something a number alone would not. To VoiceOver the caption, the graph and the sentences are one element, of role `AXUnknown`: its label is `Points used this week, to Fri 13:00`, its value is the forecast's sentence, which `qfv` prints as `valueDescription`, and the record's sentence, when there is one, is its custom content, which VoiceOver speaks after the value. Under the graph is the static text `Extra usage £12.40 of £150.00 this month`, and the panel frame grows taller. `Spare` shows `796 credits ($31.84)`, and an account that was read and has neither shows `No extra usage`. The card of an account that was never read opens to nothing more. A card with no week to draw shows one sentence that says why. In `states`, `Attilus` says `The provider gave no reset for the week, so there is no week to draw.`
- **Reach a card below the fold.** With `mixed`, `Archive Claude` is the fifth card, and it opens below the panel's edge. Run `A=$("$Q" id "Archive Claude") && "$Q" ax press "id=qotafolio.account.$A.summary" && sleep 1 && "$Q" shot archive-open id=qotafolio.panel`. As the card opens, the list scrolls by itself until the whole card shows, down to its last line, `No extra usage`. The graph's value is `At this week’s pace, the week lasts to its reset Fri 13:00 with about 39% left.`, and this week has no record sentence, so one sentence shows under the graph.
- **Make the cards compact.** With `face`, open the footer's More menu and choose Compact Cards. Run `"$Q" ax press id=qotafolio.footer.more && "$Q" ax wait id=qotafolio.footer.compactCards 3 && "$Q" ax press id=qotafolio.footer.compactCards && sleep 1 && "$Q" snap compact && "$Q" shot compact id=qotafolio.panel && "$Q" says`. `says` still prints `"ok":true`, because a line speaks as its card does. The tree holds no `moreActions` button. The PNG shows four lines, each with a mark, a name, a bar and a percentage used, and `Spare`'s is its session's, `100% used`. `Attilus` says `runs out Thu 23:45` beside its name, `Spare` says `Back at Thu 14:52`, and the two others say nothing. The menu's item now has a checkmark.
- **Open a line.** Run `"$Q" ax press "id=qotafolio.account.$("$Q" id Attilus).summary" && sleep 1 && "$Q" snap line-open && "$Q" shot line-open id=qotafolio.panel`. The card opens in place as a regular one does, with its rows, its graph and its More button, and the other three stay lines.
- **Reach a line's actions.** Right-click a line, or press Control-Return while the keyboard's ring is on it: the menu holds Rename, Reconnect, Move to Top, Move Up, Move Down and Remove Account, as the card's More menu does. `qfv` posts no click and no key, so a person does this. To VoiceOver they are the line's own actions.
- **Make the cards regular again.** Choose Compact Cards once more, by the same two presses. The next steps press a closed card's More button, which a line has not.
- **Move an account up.** Choose More on the second card, then Move Up. Run `A=$("$Q" id Attilus) && "$Q" ax press "id=qotafolio.account.$A.moreActions" && "$Q" ax press "id=qotafolio.account.$A.moveUp"`. The first summary in the tree is now `Attilus`, and `"$Q" ax find id=qotafolio.statusItem` speaks `Attilus` before `Personal`.
- **Use the footer.** Choose More in the footer. Run `"$Q" ax press id=qotafolio.footer.more && "$Q" ax wait id=qotafolio.footer.quit 3`. The menu holds `Refresh Now` (`qotafolio.footer.refresh`), `Compact Cards` (`qotafolio.footer.compactCards`), `Settings…` (`qotafolio.footer.settings`) and `Quit QotaFolio` (`qotafolio.footer.quit`).
- **Start the app again.** Close the panel by pressing the batteries once more, then run `"$Q" reopen && "$Q" ax wait id=qotafolio.panel 3`. `qfv reopen` starts a second process of the lane's build. That process exits 0, the first keeps its pid, and the panel is open.
- **Quit.** Run `"$Q" quit`. It prints `exitedAfterMs`, and `"$Q" doctor` then shows `"pid":null`.
- **Proof.** `panel-open.ax.json` and `panel-open.png` in the run folder show the four accounts. `"$Q" qota status` lists the same four accounts with the same percentages and reset times.

## Gotchas

- The panel closes when the owner clicks anywhere else, as it does for any user. A step that prints `no element matches` after the panel was open means that the panel closed. Open it again in the same chain as the step. `"$Q" log` does not show that click. A `QF_KEY_EVENT` line in the same run says that somebody is at the Mac.
- The launch asks every account once, and the player answers at once: `"$Q" log` shows one `QF_PLAYED` line for each answer. A card says an answer as soon as the store holds it, so a card that still shows the recording's history a few seconds after the launch is a failure of `panel-fresh`, whatever the minute.
- `qfv ax scroll` scrolls the panel by moving the list's scroll bar, because `AXScrollToVisible` on a panel element scrolls nothing. A press needs no scroll, since AXPress reaches a card below the fold, but a `shot` shows only what is in view.
- The lane's clock runs on from 14:05. A run longer than a few minutes moves the times that count from now, such as `As of`, and a reset that passes changes its row.
- `Refresh Now` asks each account again through the player, which gives the recording's last answer again. The engine leaves three minutes between two requests of one account, so a refresh in the first three minutes after the launch asks nothing.
- The panel shot is a window capture, so its glass is a flat grey. For a picture with its glass and nothing on the owner's screen, run `tools/views panel <recording> <folder>`, which made README.md's two. With `--compact` it draws the cards compact, and with `--open <n>` the nth card opened. It opens no app, so it proves how the panel looks, and no press and no motion. A throwaway recording outside `recordings/usage/`, as a prototype draws, goes to the tool's binary itself: `.build/DerivedData/Build/Products/Debug/views-tool panel <folder> <out>`.
- Compact Cards is kept in the lane's preferences, so the next launch of the lane has it too, until the item is chosen again or `"$Q" clean` runs.
- A card's More button and the footer's More button both carry the label `More`. Select them by id.
- Finder, Spotlight and the Dock start no second process when the app already runs. They send the running app a reopen event, and `qfv` sends none, so that entry point is not verified here. `qfv reopen` proves the second-copy path only.
- The ⌃⌥Q shortcut needs a synthetic key press. `qfv` posts none, so that entry point is not verified here.
