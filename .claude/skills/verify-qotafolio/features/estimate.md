# An estimate

A Claude lays out a body of work before any of it runs, and asks QotaFolio what share of the person's weekly limit it is likely to take. The answer says it with a range, where it goes part by part, and what it stands on. It has a number. Asked for by that number while the work runs, it says how the work goes. When the conversation that asked says that the work is over, it says what the work took beside what was estimated, and the next estimates learn from it. The app answers on its socket, at `POST /v1/estimate`, and keeps each estimate in the person's store. No tool of the plugin asks there yet, so a person meets it only through `tools/estimate --hub`. `qfv estimate` proves the path with no app on screen: the app's real hub on the app's own store.

## Sub-features

- `estimate-layout` answers a layout with its estimate, whole, and its number, and keeps it for the conversation that asked.
- `estimate-reading` answers a number, while the work runs, with what has ended in the place of what was said, and what is left of the work.
- `estimate-account` answers a number and the word that the work is over with what the work took beside what was estimated.
- `estimate-row` keeps numbers and Claude Code's own words of it, and no word of the layout and no path.
- `estimate-refusals` answers a number that is not there, and an agent that the session does not have, with one sentence each.
- `estimate-wait` answers within 2 seconds on a record of 3,000 runs.

## How to get to it (user POV)

- In a Claude Code session with the plugin, while QotaFolio runs, `tools/estimate <layout.json> --hub "$(qota socket)"`. The layout is JSON, and `kit/tests/fixtures/estimate/tickets.json` is one.
- `tools/estimate <layout.json> --hub <socket> --number 12` asks again, and `--over yes` says that the work is over.

## Driving it with qfv

Preconditions:

- None. It needs no lane and no build of the app. The first run builds `tools/hub` and `tools/estimate`, in some two minutes.

- **The whole run.** Run `"$Q" estimate`. It prints one line for each check, `ok` or `FAIL` with the first line that differs, and the time of an answer. The last line starts with `estimate: pass` or `estimate: fail`. Exit 0 on a pass. It takes some seconds once the tools are built, and nobody's word, because no app launches and nothing appears on screen.
- **What it runs.** `tools/hub --store` on a new store, into which it writes a made-up record: one account whose week reads 5 percent, ten past agents and eight turns of sessions. It posts a session with an open turn, and asks with `tools/estimate --hub` for seven builders with a ticket each. It posts three builders that ended and one that runs, and asks by the number. It posts the rest and one agent that no part has, and asks with `--over yes`. Then it reads the row with `sqlite3`, asks for what is refused, fills the record up to 3,000 runs and asks five times more.
- **What it holds.** The three answers are compared whole with the texts written by hand in `bin/qfv-estimate`, whose head works out their figures. The row's figures are held to the same arithmetic.
- **Proof.** The evidence folder is the second line of the output, in `.artifacts/verify/`. `answers.txt` holds every answer of `tools/estimate` with its exit code, and `verdict.txt` the output.
- **What it does not hold.** The migration of a store that an earlier version wrote, and what thirty days do to a row: `EstimateStoreTests` holds them. The app's own wiring, which is one closure in `Sources/App/AppContainer.swift`, and that a hidden account is not listed: `EstimateHiddenTests` holds the second.

## Gotchas

- `qfv estimate` launches no app and shows nothing on screen.
- The hub finds who asks by the caller's process and its ancestors. The run's own process is the session's seat, and `tools/estimate` runs beneath it. Run from a shell of its own, the tool gets an answer that says that no session is known to have asked, and nothing is kept.
- The texts say times in London, and how long ago the account was read is not compared, because the run goes on meanwhile.
