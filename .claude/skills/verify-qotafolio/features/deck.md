# The Deck's page

The Deck draws one card for each agent of a Claude Code session: its name, its model and effort, how full its context is, what it is doing, and its own agents at its foot. The page in `deck/` draws Kit's cards in a web view. The page is proven off screen here: a recording of `recordings/room/` is played through Kit into the page, in a web view that no window holds, and every card is asked the questions of `app/deck/proof/questions.js`. That file says what each question asks and what "drawn whole" means. [deck-window.md](deck-window.md) proves the Deck's panel over an iTerm2 window.

## Sub-features

- `deck-questions` every card answers the questions within its capture's budget, in `app/deck/proof/tests/budget.json`: each recording where its agents are at work, and `cards-5` where its agent has failed, in light and dark, at 1251 by 280, 1180 by 112, 320 by 260 and 760 by 540.
- `deck-failed` a failed card says Failed with the recording's own reason.
- `deck-requests` the page makes no request the host refuses.
- `deck-push` one push of twenty cards takes Kit 8 ms or less to make the cards and their JSON, and the page's main thread 8 ms or less to draw them, every card changed, each at the 95th percentile.

## How to get to it (user POV)

- A person sees the Deck over an iTerm2 window, and the page alone in the pictures `tools/replay --draw` writes, on the stand-in's grey. With `--pointer`, a picture is the Deck as it looks with the pointer on it: the page with the glass's round corners, and the hide button over it.

## Driving it with tools/test and tools/replay

This recipe needs no lane and no launch, and it does not use `qfv`. Nothing of the app is started, and nothing appears on screen.

Preconditions:

- The build is yours: `tools/test` and `tools/replay` write `QotaFolio.xcodeproj`. `tools/replay` builds itself when a Swift source is newer, and reads the page and the scripts from the tree at each run, so a change to `deck/` needs no build.

- **Every card of every capture.** Run `tools/test DeckProofTests`. The suite "The Deck's page, drawn from the recordings" is the kept flow. A capture with more "no" than its budget fails and prints its table. One with fewer says so as a warning: lower its budget.
- **One capture, with its picture.** Run `tools/replay cards-5 --post failed --draw 1251x260 --look dark`. It prints each card's answers, with why for each no, and the picture's path, and ends with `replay: pass` or `replay: fail`. `--post` takes `busy`, `failed`, `last` or a number. The kept flow draws `busy` for every recording, and `failed` for `cards-5` too. Read the picture.
- **The time of a push.** Run `tools/replay cards-20 --perf`. It times Kit making the cards on the Room as it stands, then the page drawing them. Each side prints its own line, `kit:` and `page:`, and the last line is `replay: pass` when both are within 8 ms at the 95th percentile. It builds in Release, as the app ships, so Kit's time is the app's. It takes a few seconds.
- **The cards themselves.** Run `tools/replay cards-5 --post 19 --json`.

## Gotchas

- Nothing appears on screen, except with `--over-iterm`. The tool fails if a window of its own is on screen at its end.
- Motion is reduced in every drawing, so each card is final at once. Motion is proven on screen with the window.
- A unit the page cuts on purpose, such as one sentence taller than its card, is a "no" on `live`, and the budget holds it. Only a fall in a count is good news.
- `--perf` leaves out painting, the bridge from the app, and the Room's taking of the posts. A page off screen that waits on timers is slowed, so the run is short, and yields through a message.
