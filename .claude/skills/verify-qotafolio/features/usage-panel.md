# Usage panel

The panel opens under the menu-bar batteries and shows one card per visible account: the provider, the plan when the provider names one, each limit with its percentage used, its reset with its day and, for the week and the model's week, whether it lasts, and a state line when the account is stale, waiting or signed out. When the newest asking brought no reading, the state line is Kit's sentence, "No reading at <day> <time>. <Reason>.", under the last reading or alone. A card opens to show the account's week as a graph with what the forecast says under it, and what the record shows when it shows something a number alone would not, then its plan and spend. The footer adds an account and holds Refresh, Settings and Quit.

## Sub-features

- `panel-open` opens the panel from the menu-bar batteries.
- `panel-cards` shows one card per account, with a spoken summary of every limit.
- `panel-states` shows last-known numbers, a waiting account and a signed-out account, each with its own action.
- `panel-no-reading` says why an account's newest asking brought no reading: with its last reading and its time kept, or alone.
- `panel-fresh` says each poll's answer as soon as the store holds it: the launch's, and a later one.
- `panel-details` opens a card to show the week's graph and its sentences, then its plan and its extra usage or credits.
- `panel-reorder` moves an account up or down from the card's More menu.
- `panel-footer` offers Add Account and a More menu with Refresh Now, Settings and Quit.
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

`face`, `states` and `failing` are Thu 26 Nov 2026 at 14:05 in London, and the lane's clock runs on from there. The words below are each recording's `says.txt`, which `CardsTests` holds.

- **Open the panel.** Click the batteries. Run `"$Q" snap before-open && "$Q" ax press id=qotafolio.statusItem && "$Q" ax wait id=qotafolio.panel 5`. The wait prints `"ok":true` and the panel's frame under the batteries.
- **Read the cards within ten seconds of the launch.** Run `"$Q" says`. It prints `"ok":true` when every card's spoken label and value equal the recording's `says.txt`, and otherwise each card that differs, with what it said and what `says.txt` says. The launch's answers land within a second, so a card that still says the recording's history here fails `panel-fresh`.
- **Read the cards.** Run `"$Q" snap panel-open && "$Q" shot panel-open id=qotafolio.panel`. In `face`, `qotafolio.accounts.list` holds four `AXButton`s with ids `qotafolio.account.<id>.summary`, where `"$Q" id Personal` prints the id. Their labels are `Personal, Anthropic`, `Attilus, Anthropic`, `Work, ChatGPT` and `Spare, ChatGPT`. `Personal`'s value is `Weekly, 47% used, resets Fri 13:00, lasts with about 46% left. Fable, 8% used, resets Fri 13:00, lasts with about 91% left. Session, 38% used, resets Thu 16:45.` Anthropic names no plan, so a Claude card has no plan sentence. `Attilus` has a week and no session: `Weekly, 62% used, resets Sun 18:00, runs out around Thu 23:45.` `Work`'s value starts `Plus.` `Spare`'s value starts `Pro 20x. Spent, back at Thu 14:52.`, and its header says `Back at Thu 14:52`. The PNG shows four cards, each limit with its bar, its reset with its day and, under the bar, the verdict when the forecast speaks.
- **See every state.** With `states`, the same chain shows `Waiting for the first reading.` on `Work`. `Spare` says `No reading at Thu 14:05. The account needs a new sign-in.` and has a `Sign In…` button, `qotafolio.account.<id>.reauthenticate`. `Attilus` says `As of Thu 13:13` in its header, and its value is `Weekly, 62% used. Session, 71% used, resets Thu 15:43. No reading at Thu 14:05. The provider could not be reached. Numbers as of Thu 13:13.` Its week came with no reset, so its week row has none.
- **See no reading.** With `failing`, `Attilus` keeps its two rows and `As of Thu 13:27` in its header. Its value ends `No reading at Thu 14:05. The provider asked the app to slow down. Numbers as of Thu 13:27.` `Work` has no rows and no plan. Its value is `No reading at Thu 14:05. The provider could not be reached.`, and a `Retry` button, `qotafolio.account.<id>.retry`, sits beside the sentence. A sentence wraps to two lines, and nothing is cut. `Personal` reads as in `face`.
- **Read a later poll.** With `failing`, three minutes or more after the launch, close the panel by pressing the batteries, then open it again: opening asks each account whose wait has passed, and `Work`'s has. Run `W=$("$Q" id Work) && "$Q" ax press id=qotafolio.statusItem && sleep 1 && "$Q" ax find "id=qotafolio.account.$W.summary"`. The value is `No reading at Thu 14:08. The provider could not be reached.`, with the minute of the new asking, a second after the open and well before the next minute. `"$Q" log` holds `QF_PLAYED Work openai.usage #2 cannotConnectToHost`.
- **Open a card.** Click a card. Run `"$Q" ax press "id=qotafolio.account.$("$Q" id Personal).summary" && sleep 1 && "$Q" snap card-open`. The card shows the Ceiling graph of the week under the caption `Points used this week · to Fri 13:00`, and the forecast's sentence under the graph, with the record's sentence after it when the week shows something a number alone would not. To VoiceOver the caption, the graph and the sentences are one element, of role `AXUnknown`: its label is `Points used this week, to Fri 13:00`, its value is the forecast's sentence, which `qfv` prints as `valueDescription`, and the record's sentence, when there is one, is its custom content, which VoiceOver speaks after the value. Under the graph is the static text `Extra usage £12.40 of £150.00 this month`, and the panel frame grows taller. `Spare` shows `796 credits ($31.84)`, and an account with neither shows `No extra usage`. A card with no week to draw shows one sentence that says why. In `states`, `Attilus` says `The provider gave no reset for the week, so there is no week to draw.`
- **Reach a card below the fold.** With `mixed`, `Archive Claude` is the fifth card, and its graph opens below the panel's edge. Run `A=$("$Q" id "Archive Claude") && "$Q" ax press "id=qotafolio.account.$A.summary" && sleep 1 && "$Q" ax scroll 'label=Points used this week' && "$Q" shot archive-open id=qotafolio.panel`. The panel's list scrolls until the graph shows whole, as a person drags the list's scroll bar. The graph's value is `At this week’s pace, the week lasts to its reset Fri 13:00 with about 39% left.`, and this week has no record sentence, so one sentence shows under the graph.
- **Move an account up.** Choose More on the second card, then Move Up. Run `A=$("$Q" id Attilus) && "$Q" ax press "id=qotafolio.account.$A.moreActions" && "$Q" ax press "id=qotafolio.account.$A.moveUp"`. The first summary in the tree is now `Attilus`, and `"$Q" ax find id=qotafolio.statusItem` speaks `Attilus` before `Personal`.
- **Use the footer.** Choose More in the footer. Run `"$Q" ax press id=qotafolio.footer.more && "$Q" ax wait id=qotafolio.footer.quit 3`. The menu holds `Refresh Now` (`qotafolio.footer.refresh`), `Settings…` (`qotafolio.footer.settings`) and `Quit QotaFolio` (`qotafolio.footer.quit`).
- **Start the app again.** Close the panel by pressing the batteries once more, then run `"$Q" reopen && "$Q" ax wait id=qotafolio.panel 3`. `qfv reopen` starts a second process of the lane's build. That process exits 0, the first keeps its pid, and the panel is open.
- **Quit.** Run `"$Q" quit`. It prints `exitedAfterMs`, and `"$Q" doctor` then shows `"pid":null`.
- **Proof.** `panel-open.ax.json` and `panel-open.png` in the run folder show the four accounts. `"$Q" qota status` lists the same four accounts with the same percentages and reset times.

## Gotchas

- The panel closes when the owner clicks anywhere else, as it does for any user. A step that prints `no element matches` after the panel was open means that the panel closed. Open it again in the same chain as the step.
- The launch asks every account once, and the player answers at once: `"$Q" log` shows one `QF_PLAYED` line for each answer. A card says an answer as soon as the store holds it, so a card that still shows the recording's history a few seconds after the launch is a failure of `panel-fresh`, whatever the minute.
- `qfv ax scroll` scrolls the panel by moving the list's scroll bar, because `AXScrollToVisible` on a panel element scrolls nothing. A press needs no scroll, since AXPress reaches a card below the fold, but a `shot` shows only what is in view.
- The lane's clock runs on from 14:05. A run longer than a few minutes moves the times that count from now, such as `As of`, and a reset that passes changes its row.
- `Refresh Now` asks each account again through the player, which gives the recording's last answer again. The engine leaves three minutes between two requests of one account, so a refresh in the first three minutes after the launch asks nothing.
- The panel shot is a window capture, so its glass is a flat grey. See Evidence in `../SKILL.md` for a picture with glass.
- A card's More button and the footer's More button both carry the label `More`. Select them by id.
- Finder, Spotlight and the Dock start no second process when the app already runs. They send the running app a reopen event, and `qfv` sends none, so that entry point is not verified here. `qfv reopen` proves the second-copy path only.
- The ⌃⌥Q shortcut needs a synthetic key press. `qfv` posts none, so that entry point is not verified here.
