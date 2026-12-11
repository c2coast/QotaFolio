# The Health list

The Health list says, in order, what is set up and what has stopped working: QotaFolio, each account, Claude Code, the Deck's switch, reading iTerm2's panes, updates, open at login, and the sessions at work on an account that is not in QotaFolio. Each line says what is true, and the step a person takes when there is one. A person reads it with `qota doctor` in a terminal. The running app writes the list, because macOS judges the permission to read iTerm2's panes for each program, and `qota doctor` asks the app's hub for it. `qfv health` proves the path with no app on screen: the lane's own `qota doctor` against the app's real hub, with a stand-in Mac in place of the app's host. Settings and the panel's first steps show the same lines, and are proved on the stage by `qfv steps`.

## Sub-features

- `health-not-running` says that QotaFolio is not running and what to do, and exits 2, when no hub answers.
- `health-list` prints every line, in the order of the parts, each with its state, its title and what is true, and the step under a line that has one, and ends with the summary, which counts what waits and what stopped, or says `Nothing waits for you.`
- `health-sessions` says of the sessions at work whether one runs on an account that is not in QotaFolio, or on a plan with no weekly limit.
- `health-older` says that the app that is running is older than this `qota`, and exits 5, when the hub does not know the question.

## How to get to it (user POV)

- In a terminal, run `qota doctor`. Through `~/.local/bin/qota`, this is the running app's `qota`.
- Settings' Health tab shows the same lines, and the panel's first steps are the lines that wait for the person. [First steps and the Health tab](./first-steps.md) proves both on the stage.

## Driving it with qfv

Preconditions:

- No instance of the lane runs. `qfv health` refuses while one does, because the lane's app holds the same socket. Run `"$Q" clean` first if `"$Q" doctor` shows a `pid`.

- **The whole run.** Run `"$Q" health`. It builds the lane when its build is stale, then prints one line for each check, `ok` or `FAIL` with the first line that differs, and the list the stand-in Mac printed. The last line starts with `health: pass` or `health: fail`. Exit 0 on a pass. It takes about a minute, and nobody's word, because no app launches and nothing appears on screen.
- **What it runs.** The lane's `qota doctor` four times. With no hub at the lane's socket: exit 2 and the one line, with the lane's version. Against `tools/hub --health`, the app's real hub, whose stand-in Mac has Alpha signed in, Beta refused with the words `Refresh token not found or invalid`, Claude Code not connected, the Deck on, no permission to read iTerm2's panes, updates on, no login item and no session: exit 0 and every line. Then the run's own process posts a session whose week no account has, and then a session on a plan with no weekly limit, and the Sessions line is read after each. Last, against `tools/hub` with no list, as an older app would be: exit 5.
- **What it holds.** Each text is compared whole with the text written by hand in `bin/qfv-health`, from the contract and the stand-in Mac in `tools/hub.swift`, never from the Health list's own code. The first line that differs is the failure.
- **Proof.** The evidence folder is the second line of the output, in `.artifacts/verify/`. `answers.jsonl` holds every answer with its exit code, stdout and stderr, and `verdict.txt` the output.
- **What it does not hold.** The real facts: the app's own permission, its login item, its accounts, and the link to Claude Code. Each is a pure line, held by `HealthTests`, and the app's reads of them are small closures in `Sources/App/AppContainer.swift`. They are read on the stage, with his word, by the views that show the list.

## Gotchas

- `qfv health` launches no app and shows nothing on screen.
- The version in the first line is the lane's `qota --version`. The stand-in Mac's own line says `stand-in`, because `tools/hub` is no app.
- The run's own process is the seat of the sessions it posts, so the hub drops them when the run ends. It stops `tools/hub` by pid and removes the lane's support folder when it made it.
