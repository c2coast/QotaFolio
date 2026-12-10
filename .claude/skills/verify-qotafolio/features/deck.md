# The Deck's page

The Deck draws one card for each agent of a Claude Code session: its name, its model and effort, how full its context is, what it is doing, and its own agents at its foot. The page in `deck/` draws Kit's cards in a web view. Its window is not built yet, so the page is proven off screen: a recording of `recordings/room/` is played through Kit into the page, in a web view that no window holds, and every card is asked the questions of `app/deck/proof/questions.js`. That file says what each question asks and what "drawn whole" means.

## Sub-features

- `deck-questions` every card answers the questions within its capture's budget, in `app/deck/proof/tests/budget.json`: each recording where its agents are at work, and `cards-5` where its agent has failed, in light and dark, at 1251 by 280, 1180 by 112, 320 by 260 and 760 by 540.
- `deck-failed` a failed card says Failed with the recording's own reason.
- `deck-requests` the page makes no request the host refuses.
- `deck-push` one push of twenty cards, every card changed, takes 8 ms or less of the page's main thread at the 95th percentile.

## How to get to it (user POV)

- The Deck has no window yet. A person sees the page in the pictures `tools/replay --draw` writes, on the stand-in's grey.

## Driving it with make test and tools/replay

This recipe needs no lane and no launch, and it does not use `qfv`. Nothing of the app is started, and nothing appears on screen.

Preconditions:

- The build is yours: `make test` and `tools/replay` write `QotaFolio.xcodeproj`. `tools/replay` builds itself when a Swift source is newer, and reads the page and the scripts from the tree at each run, so a change to `deck/` needs no build.

- **Every card of every capture.** Run `make test`. The suite "The Deck's page, drawn from the recordings" is the kept flow. A capture with more "no" than its budget fails and prints its table. One with fewer says so as a warning: lower its budget.
- **One capture, with its picture.** Run `tools/replay cards-5 --post failed --draw 1251x260 --look dark`. It prints each card's answers, with why for each no, and the picture's path, and ends with `replay: pass` or `replay: fail`. `--post` takes `busy`, `failed`, `last` or a number. The kept flow draws `busy` for every recording, and `failed` for `cards-5` too. Read the picture.
- **The time of a push.** Run `tools/replay cards-20 --perf`. It ends with `replay: pass` when the 95th percentile is within 8 ms. It takes a few seconds.
- **The cards themselves.** Run `tools/replay cards-5 --post 19 --json`.

## Gotchas

- Nothing appears on screen. The tool fails if a window of its own is on screen at its end.
- Motion is reduced in every drawing, so each card is final at once. Motion is proven on screen with the window.
- A unit the page cuts on purpose, such as one sentence taller than its card, is a "no" on `live`, and the budget holds it. Only a fall in a count is good news.
- `--perf` leaves out painting and the bridge from the app. A page off screen that waits on timers is slowed, so the run is short, and yields through a message.
