# The Deck's recordings

Each file here is a cast: agents with their own scripts, in plain words (`tools/standin-cast.py` says how a cast is written). `tools/standin cast <name> --record recordings/room/<name> --hub <socket of tools/hub>` plays one on a real Claude Code session and records it (the head of `tools/standin` says how). Making a recording again gives the same agents, texts and cases. Only ids, times and the lengths of waits differ. `checks/room-recordings.test.mjs` holds each recording from the mod's side, with values worked out by hand from the cast. Kit's tests do the same from the other side: they read `posts.jsonl`, and expect values worked out from the cast.

`deck-place` is not a recording. It is for `qfv deck` (`.claude/skills/verify-qotafolio/features/deck-window.md`), which runs it with `tools/standin --tty` on an iTerm2 window's own terminal, to prove that the Deck lies on the agent rows. Three agents stream for about 110 s, each round a text that streams for 2.5 s and a Bash call of 4 s, so that a quiet minute and the first steps of the run have agents at work. The main loop then waits for the file `go-six` in the session's working folder, and when it comes launches three more, which stream for about 55 s, so six agents are at work: five rows and "↓ 1 more". Every agent then waits for the file `go-end` and ends, and each wait gives up after 100 s. The files are made by the caller, so the steps of the run fix when the agents join and end, and not the clock.

`rows-1`, `rows-3` and `rows-6` are not recordings either. They launch one agent, three and six, each for 16 to 30 s, so that `tools/screens` can draw the agent rows with one agent, three, and five with "↓ 1 more". `rows-shell` launches two: one starts a shell of 30 s in the background and ends its turn, so its row says "waiting on 1 shell" in place of a time, and the other works for 28 s.

`work` is what each turn of a session took: two agents at once, a message to one of them, and a workflow of two. `qfv room` plays it for `room-work`. `recordings/room/work/posts.jsonl` holds it beside a session of an older plugin, the two posts of `recordings/room/limits/`, which say no work. To make it again, record the cast into a folder of its own, `/tmp/qf-rec/work`, then name its session `session-2`, of process 2000, and move its times back so that its first post falls between the two:

    jq -c --slurpfile p /tmp/qf-rec/work/posts.jsonl '($p[0].at - 1796998192830) as $by | .pid = 2000
      | walk(if . == "session-1" then "session-2" elif type == "number" and . > 1.7e12 then . - $by else . end)' /tmp/qf-rec/work/posts.jsonl \
      | sort -m -t: -k2,2n - recordings/room/limits/posts.jsonl > recordings/room/work/posts.jsonl

`room-resume` and `room-reload` are not recordings either. `qfv room` plays them on a real Claude Code, interactive (`.claude/skills/verify-qotafolio/features/room.md`). In `room-resume` an agent ends and, 42 s later, after Claude Code's list has forgotten it, the main loop resumes it by its id with `send_id`. In `room-reload` three agents work in the background while `qfv room` changes the plugin copy's code, so that Claude Code loads the plugin again when the main loop's turn ends.

`deck-press` is not a recording either, and it launches no agent. `qfv room` plays it interactive to type `/deck` into a real session: the main loop's turn waits six seconds in Bash, so that the first `/deck` is typed while a turn runs.

Each row of the second table, "Which rule each case is for", names a rule of what a card says, in a few words. A card is an agent of the main session. "ctx" is the share of the window, as a card says it, at the end.

| Recording | Cards | Agents | The agents, by name |
|---|---|---|---|
| `cards-3` | 3 | 3 | Time each step of the export (sonnet medium, ctx 49) · Read the exporter code (haiku low, ctx 0) · Check what the docs say about batching (opus medium, ctx 79) |
| `cards-5` | 5 | 6 | Draft the 2.4 changelog (haiku low, ctx 50) · Run the unit tests (sonnet medium, ctx 80) · Run the style check (opus high, failed) · Update the install guide (opus medium) with an agent of its own with no description, named by its type, `general-purpose` (haiku medium) · Watch the staging build (haiku low, stopped) |
| `cards-8` | 8 | 8 | Port the queue client (sonnet high, ctx 30) · Review the queue client tests (haiku low, ctx 0) · Review the queue client benchmarks (haiku low, ctx 49) · Summarise the open queue tickets (opus medium, ctx 100, then compacted) · Check the message schema (sonnet medium, ctx 60) · Plan the rollout order (opus max, ctx 15) · Check the canary health (haiku medium) · Find the owner of each topic (sonnet low) |
| `cards-10` | 10 | 10 | Check the account screen · Check the alert rules · Check the build ×2 · Check the sign-in flow · Check the history graph · Check the export · Check the about page · Check the keyboard shortcuts · Check the menu bar strip (opus medium, ctx 49) |
| `cards-20` | 20 | 20 | Audit licences (haiku low, ctx 3) · Trace the double alert sound (sonnet medium, 12) · Port settings to the new store (sonnet high, 25) · Profile cold start (opus high, 41) · Draft release notes for 2.5 (haiku medium, 7) · Find every caller of the old poll loop (sonnet low, 18) · Fix flaky retry test (haiku low, 49) · Check Sparkle feed signatures (opus medium, 55) · Read the keychain migration code (sonnet medium, 64) · Write tests for the pace function (opus max, 79) · Bump dependencies (haiku low, 82) · Compare the two forecast curves (opus high, 91) · Review PR 212 (sonnet low, 5) · Rename Provider to Source in the docs (haiku medium, 33) · Summarise last week's crash logs (sonnet high, 22) · Reproduce the sign-in timeout on slow networks (opus medium, 15) · Dark mode icon audit (haiku low, 88) · Map the hub's error paths (sonnet medium, 46) · Rewrite the README install steps (sonnet low, 9) · Verify clean build on macOS 13 (haiku medium, 60). At post 5 all twenty are at work and their live lines differ: six shell calls, four texts being written, ten that have just read, edited, written or searched |
| `families` | 3 | 16 | Migrate the database layer (1 own agent: Write the rollback script) · Migrate the API layer (3: Port the account endpoints · Port the report endpoints ×2, and the first of those has Check the report paging, a third level) · Migrate the web client (8: Update the sign-in / settings / history / alerts / account / export / about / help page) |

## Which rule each case is for

| Rule | Where |
|---|---|
| markdown, and a table | `cards-3` Time each step: the answer holds a table. `cards-8` the main loop's answer has a list. `cards-5` Draft the changelog writes a markdown file. The mod flattens a `said` line to one line, so the table arrives as one line of cells. |
| sentences | every said line. `cards-8` Check the message schema is a paragraph of eight sentences. |
| the same prose twice | No recording folds two equal prose units in a row: an action stands between each pair, so they are never in a row. Kit's hand-written posts hold the fold, in `kit/tests/CardTranscriptTests.swift`. The recordings hold the same sentence said in three steps with an action between: `cards-3` Read the exporter code says "Let me read the three files.", and `cards-10` Check the menu bar strip says "Looking at the menu bar strip again.", each three units. |
| a notice seen before | `cards-5`, the main loop: two notices of one finished command, `Background command "Run the smoke test" completed (exit code 0)`. A notice lands only in the main loop's lines. |
| the same action again | `cards-3` Time each step: "Time the render step" three times in a row. `cards-5` Run the unit tests: the same run, then a sentence, then the same run twice, so the card shows it once and then ×2. |
| a run of one MCP operation | `cards-3` Check what the docs say: `mcp__docs__search` three times. `cards-8` Find the owner of each topic: two searches, then a fetch. |
| a run of Read, Edit, Write | `cards-3` Read the exporter code: Read ×5. `cards-8` Port the queue client: Read ×3, Edit ×2. `cards-5` Draft the changelog: Read ×2, Write. Grep and Glob are not in the tools of the Claude Code build the recordings were made on, so no recording holds one. |
| several launches | the main loop of every recording launches 3 to 20 agents at once. |
| Bash with a description, and a raw command | a description: most Bash calls. Raw: `cards-8` `cd src/queue && ls`, `echo https://example.com/health/queue`. `cards-5` `cat docs/integration.log`. |
| a path | `cards-3`, `cards-5`, `cards-8` Read, Edit and Write paths are written from the working folder, `/private/tmp/qf-room-mod/work`, in the events. The home path `~` cannot be made: `privacy.test.mjs` refuses every home path, and the stand-in's home is a scratch folder. |
| a failed exit | `cards-5` Run the unit tests ends with `cat docs/integration.log`, which gives `exit 1` and `ok: false`. |
| notices | a message from a task: `cards-5`, the main loop (above). An agent's notice: Claude Code 2.1.341 tells the main loop of `cards-5` `Agent "Watch the staging build" was stopped by Claude`, which takes a turn of the cast's main loop. A compaction: `cards-8` Summarise the open queue tickets, `before` over 1 000 000 and `after` under 3 000. A message from one agent to another: the brief of every agent is a message from its parent. A message between two named agents is not made: the Agent tool of a headless session takes no name. |
| context bands | 0: `cards-3`, `cards-8`. 49: `cards-3`, `cards-8`, `cards-10`. 50: `cards-5` Draft the changelog. 79: `cards-3` Check what the docs say. 80: `cards-5` Run the unit tests. 100: `cards-8` Summarise the tickets, at the request before its compaction. `cards-20` holds 3 to 91, four in the low band (55, 60, 64, 79), three nearly gone (82, 88, 91) and 49. |
| Failed, and Stopped | `cards-5`: Run the style check fails on a plan's usage limit, with `API Error: Request rejected (429) · You have hit your usage limit for this plan.`, and Watch the staging build is stopped by hand (`status: stopped`, no failure). |
| models in a family | `families`: the layers run on opus, opus, sonnet, and the agents under them on sonnet and haiku. Every card has its own model and effort in `cards-10`, and in `cards-8` but one. A card with no model of its own takes its parent's: Check what the docs say about batching (`cards-3`) and Summarise the open queue tickets (`cards-8`) show opus. |
| a tail that starts mid-sentence | `cards-8` Check the message schema writes a text of 990 characters over several seconds: a post shows its last 400, which starts inside a sentence. |
| the name | the name is the description in every recording but one. In `cards-5` the agent of Update the install guide has no description, so it goes by its type, `general-purpose`. No agent has a name: the Agent tool of a headless session takes none. |
| MCP and path words | `mcp__docs__search` and `mcp__docs__fetch` (server `docs`). `cd src/queue && ls` in `cards-8`. `select:WebFetch,WebSearch` is a ToolSearch call in Check the message schema. `https://example.com/...` is in the echo of Check the canary health and the fetch of Check the message schema. |
| a tool still running | every recording: a Bash call with a description runs for 2 to 13 seconds, so posts show `doing.tool` with its caption. `cards-20`: six cards at once at post 5, and the other fourteen show their last quick call. |
| own agents' short names | `families`: Update the … page ×8 (the verb goes, "the" and "page" are shared), Port the account endpoints, Port the report endpoints ×2 (equal names, to be numbered). |
| right to left | `cards-5` the agent of Update the install guide says `لا توجد بيانات لهذا الأسبوع بعد.` (Arabic) as its answer, and in its last said line. |
| two cards with one name | `cards-10` Check the build ×2. |
| two names that start alike | `cards-8` Review the queue client tests, Review the queue client benchmarks. `cards-10`: nine names start with "Check the". |

## What is not made

- The home path as `~`, for the reason in the row "a path".
- No model: every agent gets a model from its own first request.
- Grep and Glob: the Claude Code build the recordings were made on, 2.1.341, has neither tool.
- A message from one agent to another, with names, and a card with a name: a session with a teammate in a pane can do both (`tools/standin team`), and is not recorded here.
