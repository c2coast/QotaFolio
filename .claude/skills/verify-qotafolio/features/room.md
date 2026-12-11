# The Room

The Room lists every agent of a Claude Code session that has not ended, three levels deep, with its model, its effort, how full its context is and what it is doing now. A person reads it with `qota room` in a terminal, and Claude reads it with the plugin's `room` tool. Each session posts its agents to the app's hub over one socket, and `qota room` asks the hub for the text. Each post also carries the week of the session's plan, which the app reads to say which account the session runs on, and the `usage` tool marks that account. `qfv room` proves the whole path with no app on screen: the app's real hub, real Claude Code sessions with the worktree's plugin, and the lane's own `qota`. The sessions run on a stand-in model, so no plan is spent.

## Sub-features

- `room-levels` lists an agent three levels deep under its parents.
- `room-row` shows each agent's model and effort, a context share, and what it is doing.
- `room-waiting` says that a parent whose agent still works waits on it, and never that it is idle.
- `room-listed` lists no agent that has ended.
- `room-agent` prints one agent's lines for `qota room <number>`.
- `room-resume` lists an agent at work again when a message resumes it, after Claude Code's list has forgotten it.
- `room-reload` keeps the room true when Claude Code loads the plugin again while agents work: each agent at work is listed at work, and none that has ended.
- `room-team` lists a teammate in its own pane under its lead, with the pane's own model and effort, both one launched before the lead's `/clear` and one launched after it.
- `room-ends` drops a session's room within 1 s of its process ending.
- `room-tool` answers Claude's `room` tool with the hub's text, with the session's agents in it.
- `room-cases` answers a hub that does not answer (exit 4), no hub (exit 2), a request of another protocol (410), and a post of protocol 1, which only an older plugin sends (410).
- `room-week` tells the hub the week of the session's plan with each post, once Claude Code has read the limits from an answer, and says it is unknown before that.
- `usage-mark` marks the session's account in the `usage` tool's text, when exactly one signed-in account has the session's week.
- `room-focus` tells the hub whether the session's terminal pane has the focus, at each change, on a build that tells a mod, 2.1.333 or later. On an older build the session's focus is unknown.
- `room-decks` tells the app, at each change, the deck of every session: its cards and its focus. A session's deck leaves within 1 s of its process ending.

## How to get to it (user POV)

- In a terminal, run `qota room`, or `qota room <number or name>` for one agent. Through `~/.local/bin/qota`, this is the running app's `qota`.
- In a Claude Code session with QotaFolio's plugin, Claude calls the `room` tool.

## Driving it with qfv

Preconditions:

- No instance of the lane runs. `qfv room` refuses while one does, because the lane's app holds the same socket. Run `"$Q" clean` first if `"$Q" doctor` shows a `pid`.
- The lane holds no store. A launch leaves the stage's store behind, and the usage checks fail on it. `"$Q" clean` removes it.

- **The whole Room.** Run `"$Q" room`. The Claude Code build is the pinned one, as `tools/standin` says. It builds the lane when the build is stale, then prints one line for each check, `ok` or `FAIL` with what was not so, and the answers it judged by. The last line starts with `room: pass` or `room: fail`. Exit 0 on a pass. It takes about a minute.
- **The oldest build in use.** Run `"$Q" room --build 2.1.332`. The build is downloaded once into `/tmp/qf-standin-builds/`, as `tools/standin` says.
- **What it runs.** `tools/hub` at the path the lane's `qota socket` prints, with its `--work-log` and its `--deck-log`. Then four sessions of `tools/standin` with the worktree's `plugin/` and the lane's `qota`: the room script headless; the room script interactive with `--focus`, whose terminal reports the focus in, out and in again; the team script interactive, in which the lead launches a teammate in a pane, the session runs `/clear`, and the lead launches a second teammate; and the roomtool script headless, in which the model calls the plugin's `room` tool and its result must be the hub's text with the session's agents in it. `qota room` is asked about each four times a second while it runs. Then the casts `room-resume` and `room-reload` interactive. In `room-reload`, once `qota room` lists the long agent at work, `qfv room` appends a comment to the plugin copy's `mod/register.ts`, as a merge into the live checkout changes the code every session loads. Then the room script headless again with `--limits`. Then it seeds the lane's store, and runs the usagetool script headless three times with `--limits`: the week of one account, the week two accounts share, and a week no account has.
- **What it holds.** Each `room-*` sub-feature above, from what `qota room` printed, and for `room-tool` from the tool's own result. An agent's expected model and effort are what its own requests carried to the stand-in model. The row checks read the answers in which each agent is at work. An agent that has ended is not listed, so `room-listed` holds every answer to that. The room script's failing agent ends at its first request, so no check needs a row of it.
- **What it holds of a resume and a reload.** The times come from the stand-in: each request of each agent of the cast, in its `dump/index.jsonl`, and for the reload the moment the session's screen says `qotafolio: reloaded`. For `room-resume`, the agent was resumed 40 s or more after its end, so Claude Code's list had forgotten it; no answer from 2 s after its end to its resume lists it; and an answer after its resume lists it at work. For `room-reload`, the screen says the plugin was loaded again while two agents still worked; each of them is listed at work in an answer after it; and no answer lists an agent 2 s or more after its last request.
- **What it holds of the week.** For `room-week`, the work log's lines in each session's span. The four sessions with no limits say `unknown` on every line. A session with `--limits` has a line with that reset, to the minute, within 1 s of the stand-in's first answer in its index, and every line after it says the same. A line between the first answer and that line may say `unknown`: its post left before Claude Code read the answer's headers. No line says another week.
- **What it holds of the decks.** For `room-focus`, the deck log's lines in the interactive room session's span, held to the stand-in's `focus.log`: on 2.1.333 or later, each report reaches the deck as `focused` or `blurred` within 1 s; on an older build, every line says `unknown`. For `room-decks`, in each of the four sessions, the first line without the session's deck comes within 1 s of its process ending.
- **What it holds of the mark.** For `usage-mark`, the `usage` tool's result in the session's next request. Its heading of the account whose week `--limits` is, and no other, says `this session's account`; with the shared week and the week no account has, none does. The result is also what the lane's `qota usage` prints with `QOTA_SESSION_WEEK` set to that week, run just before the session and just after it.
- **The store.** No app is launched, so `qfv room` writes the lane's store itself: the frozen record, `kit/tests/fixtures/usage-history.json`, through the lane's own `migrate`, as three accounts, two of which share a week. Each account's expected week is its weekly window's reset in that file, moved on by whole days so that it lies after now, because Claude Code drops a limit whose reset has passed. `qfv-room`'s head says the rest.
- **Proof.** The evidence folder is the second line of the output, in `.artifacts/verify/`. `answers.jsonl` holds every answer with its time and exit code. `verdict.txt` holds the output. `work.log` is the hub's work log, `deck.log` the decks it told of, `store.txt` what `migrate` wrote, and `usage-<case>-before.txt` and `-after.txt` what `qota usage` printed around each usagetool session. Each session's folder holds the stand-in's index of requests.

## Gotchas

- `qfv room` launches no app and shows nothing on screen, so it needs nobody's word.
- A stand-in session needs the lane's `qota`, the one inside its build's app bundle. The plugin runs only a `qota` whose real path ends in `.app/Contents/MacOS/qota`. With any other file, such as a script that prints the socket's path, the plugin posts nothing, and the room stays empty while the session passes.
- It stops the hub and every session it started, by pid. It removes each stand-in's folder under `/tmp`, the store it seeded, and the lane's support folder when it made it. It keeps the lane's build and the evidence.
