# The board's shapes

The shapes that the machines of the board hand to each other, in one place, because every machine reads or writes one of them. A machine is a plain module of JavaScript with no dependency but the data in `vendor/`. It touches the Mac only through `host.mjs`, so the same modules run on Node, where the tests are, and in the Mac's own JavaScript engine inside `qota`. `board.mjs` is the one entry, and its head says what each call does. `example/` holds a small made-up work with one file for each call.

## 1. The call

One JSON object, whatever the verb. A word of the command gives a part of it too, as `--root <folder>`, and a word with no `--` is a path. `--args <file>` names a file whose JSON is the args.

```jsonc
{
  // the work, for `read`, in whatever form it has: a plan, tickets, briefs, a script, or words alone
  "paths": ["plan.md", "tickets/"],                // files, and folders whose pages at the top are the work
  "text": "the work said in words",                // beside the paths or alone
  "words": [{ "at": 1798761600, "text": "…" }],    // what the person typed, oldest first, each with its moment in seconds
  "root": "/abs/folder the work is about",         // the folder the call is made in, when left out

  // who asks, for every verb
  "asker": { "loop": "main", "seat": "the agent's own id", "model": "opus", "effort": "high", "context": 120000, "holds": 367000 },   // `seat` keeps two estimates of one session apart. `holds` is where a conversation of this person is compacted, 367,000 when left out. The rest is the lead of a drawing that names none

  "way": "better",                                 // for `draw`: a second way of the same work. Left out, the first
  "drawing": { },                                  // for `draw`: section 3
  "page": "…",                                     // for `say`: what the expert wrote
  "script": "…", "args": { }                       // for `workflow`: a script as text, in place of a path, and the args it is called with. `read` plays a script that is handed in with the same args
}
```

## 2. `intake`: what a program can read out of it, before any mind does

Written by `take.mjs`, with the page an expert reads in place of the sources. Nothing in it is a judgment. `tokens` is counted by `tokens.mjs`; a file that is not read and is longer than 60,000 characters is sized at 0.38 tokens a character, as every machine sizes a text that it does not count.

```jsonc
{
  "root": "/abs/folder the work is about",
  "sources": [{ "id": "S1", "path": "/abs/plan.md" | null, "text": "…only when path is null",
                "role": "work|workflow|asked", "level": "work|consulted|asked",   // work: handed in, or ordered read by a short hand-in; only these are itemised and counted. consulted: sized, and its names looked up
                "chars": 41200, "lines": 410, "tokens": 11100,
                "depth": 0, "namedBy": null | "S1:9", "ordered": true,  // depth 0 was handed in, 1 is named by it, 2 by that; ordered: a sentence tells its reader to read it
                "fields": { "status": "ready-for-agent", "blocked by": "01" } }],   // its labelled lines, when it has any. What the person typed is a source too, `S0`, of the role `asked`: it holds `id`, `role`, `level`, and `rows`, which are the call's `words`
  "parts":   [{ "source": "S3", "line": 348, "to": 366, "title": "P14. The Deck page", "tokens": 943, "namedBy": ["S1:16"] }],   // the parts of a page that the work sends its reader to. A page with parts is the work's only there
  "items":   [{ "id": "I1", "source": "S1", "line": 120, "text": "…", "under": ["## Phase 2", "### Tickets"], "form": "heading|bullet|number|checkbox|row|sentence", "done": false, "rule": true, "data": true }],   // rule: one to keep, not a thing to do. data: a row of measurements. Either is there only when true
  "names":   [{ "word": "deck/page.js", "kind": "path|symbol|line|command|quote|url|skill|agent", "at": ["S1:120"], "found": true | false | null, "chars": 9000, "count": 14, "note": "where it was found, or what stands nearest when it was not" }],   // false only for what can be shown wrong; null: not found, and it may be still to make or another system's. count: what a folder or a glob holds
  "claims":  [{ "at": "S1:88", "says": "twelve providers", "test": "count providers/*.json", "got": 13, "holds": true | false | null }],   // null: another count, and maybe of another thing. It is not on the page
  "every":   [{ "at": ["S1:131"], "says": "each provider", "n": 13 | null, "how": "glob providers/*.json", "order": true, "times": 2 }],   // order: it stands in something to do. times: how often it is said
  "open":    [{ "at": "S1:140", "says": "either a page or a native view, to be decided", "weight": 4, "also": { "at": "S2:75", "says": "…" } }],   // weight: how plainly it is open. also: the place that says otherwise
  "unread":  [{ "path": "/abs/file or folder", "chars": 9000 | null, "tokens": 3100 | null, "why": "guide|code|data|folder|secret|or a few words", "namedBy": ["S2:53"], "ordered": false, "entries": 12, "closed": true }],   // closed: a folder outside the work, which is not listed for being named. named, and not opened as a source. entries: for a folder that could be listed. secret: its name is one that secrets go by, and it is never opened
  "refused": ["/abs/folder or file"],                                  // what macOS did not let be read. Nothing of it is anywhere in the intake
  "gaps":    ["a sentence"], "past": true,                             // what was not looked through, which would pass for not being there. past: git could say what the folder once held
  "plays":   [{ "source": "S2", … }]                                   // each script that was handed in, as section 6 has it; `take.mjs` leaves the list empty and `read` fills it
}
```

## 3. `drawing`: the work, kept apart from the crew

Written by the expert from the intake and the files. The one shape a mind fills in.

```jsonc
{
  "name": "…",
  "root": "/abs/folder the paths are in",                          // left out, the intake's
  "lead": { "model": "opus", "effort": "high", "context": 120000 }, // the session that runs it, and what its conversation holds now; left out, the call's `asker`
  "ends": [{ "id": "E1", "what": "what has to exist when the work is over", "from": { "at": "S1:120", "quote": "the source's own words" }, "known": "how anyone will know it is there and right", "paths": ["deck/page.js"] }],
  "open": [{ "id": "O1", "question": "what nobody has decided", "from": {…}|null, "ways": ["…", "…"], "settledBy": "J2" | null }],
  "jobs": [{
    "id": "J1", "does": "…", "kind": "find|decide|make|check|redo|close",
    "for":   ["E1", "O1", "J7"],        // what it serves: an end, an open question, or a job that uses what it gives
    "needs": ["J2", "O1"],              // what has to be there first
    "reads": ["path, folder or glob"], "writes": ["path"],
    "times": { "n": 6, "basis": "counted|stated|assumed|range", "how": "glob …", "low": 4, "high": 9 },   // how many alike; low and high only for a range
    "steps": 14,                        // the tool calls ONE of them takes, counted for an agent at high effort. `"stepsAt": "medium"` beside it says another. The price turns them to the effort of whoever does the job
    "exact": null | "what program would do it exactly",
    "from": {…} | null                  // null when the source does not say it and it follows all the same
  }],
  "crew": [{ "id": "C1", "jobs": ["J1", "J2"], "by": "session|subagent|pane|workflow|program", "type": null | "agent type", "model": "opus", "effort": "high", "count": 6, "carries": ["paths each is handed at its start"], "after": ["C0"] }],
  "leftOut": ["what the source names and this drawing leaves out, and why"]
}
```

The **work** is `ends`, `open` and `jobs`. The **crew** is who does it. The same work with another crew is the same drawing with another `crew`, and that is how two ways of working are laid side by side.

## 4. `finding`: what a machine saw

Written by `look.mjs` from a drawing and its intake, and by nothing else. A finding is a fact about the drawing with where it can be seen. It is never advice.

```jsonc
{ "id": "F1", "machine": "twice", "saw": "one plain sentence", "at": ["J3", "J5", "S1:120"], "stake": ["J3","J5"], "share": 0.12, "rank": 0.3, "shown": true }   // stake: the jobs whose usage hangs on it, and share how much of the whole that is, or of all steps before there is a price. rank: by which the findings are ordered. shown: the program checked it on the disk; false: it rests on the drawing's own words
```

`twice` adds `tokens`, what is read again, and `open` adds `ways`, the answers there are, and `settled`, true where a job of the drawing settles it.

The machines: `untrue` (a claim or a name that does not hold), `nobody` (an end or a source item that no job serves), `idle` (a job that serves nothing), `open` (an undecided question and every job that hangs on it), `order` (a job that uses what is not made yet, or two that write one file at once), `twice` (one thing found, read or made by several), `exact` (a job a program does exactly), `check` (an end nothing checks; a check after everything it should have shaped; a check of a check), `late` (what may change after it was proved, and a standard that those who make are not given), `crowd` (a start paid many times for little work, or too much in one conversation).

## 5. `price`: what each part takes

Written by `price.mjs`. Quantities come from the drawing and the disk. The rates, a person's own by section 7 or `rates-default.json`, which holds nobody's, turn tokens into units and units into a share of a week.

```jsonc
{ "name": "…",
  "jobs": { "J1": { "units": 3.1 } },
  "crew": { "C1": { "units": 9.4, "starts": 1.9, "reading": 2.2, "steps": 5.3, "handling": 0.7, "agents": 6, "stepsEach": 41, "requests": 16, "context": 186000, "model": "opus", "effort": "high" } },   // `reading` is the files it is given or opens, `context` the tokens one of its conversations ends on, `handling` what the lead takes for this line, which is not in its `units`. `"compacted": 2` beside them: it outgrew what a conversation holds so many times
  "handling": 2.0,                                                  // the lead's own: briefs, waiting awake, reports
  "total": { "low": 20, "likely": 31, "high": 52 },                 // eight cases of ten lie between low and high. Jobs or crew, with handling, add up to likely
  "week": [{ "of": "Studio", "low": 0.008, "likely": 0.013, "high": 0.021, "by": { "opus": 0.012, "sonnet": 0.001 } }] | null,   // for each account whose record has a price for every model of the work; `by` is the likely share on each model
  "borrowed": ["sonnet"],                                           // the models on which too few of the person's own agents are on record, so their rates are everybody's and the range is wider
  "files": [{ "path": "/abs/plan.md", "readers": 8, "units": 1.0 }], // largest first
  "notes": ["what it could not see"] }
```
A unit is one dollar of list price, inside the board only. Nothing a Claude or a person reads says dollars.

How a drawing is read for its price:
- `times.n` is how many have to be done in all. The `count` agents of a line share them out. Two lines that hold one job share it too. More agents than items split an item, and each still opens its files.
- Where `times.how` names a glob that the job also `reads`, each item reads its own file of it. Any other path is read whole, once in a conversation.
- A line whose `count` equals `times.n` is one agent for each item, so its agents follow the count's range.
- What a session does before its agents and after them is two lines of the crew.
- Steps are counted as at `high`, whoever will take them, and the price turns them to the line's effort. Whoever counts steps from a brief does not see the effort in it.
- A picture under `reads` is 2,000 tokens, however large its file.
- A seat that builds, waits for its readers and goes on may be one line: `room` lays out jobs and not lines.

## 6. `play`: a workflow's script, played before it runs

Written by `play.mjs`.

```jsonc
{
  "name": "…", "does": "the script's own description",
  "plays": 2000, "played": 2000,                                  // how many reached the script's end
  "agents": { "low": 88, "likely": 109, "high": 130 }, "most": 212,   // a tenth of plays lie under low and a tenth over high; most is the highest count any play gave
  "deep": 5, "atOnce": 10,                                        // agents one after another on the longest chain; the most at once in the likely play
  "roles": [{
    "id": "R1", "label": "search:*", "phase": "Search", "script": null | "child workflow", "line": 212,
    "model": "sonnet" | null, "effort": "high" | null, "type": null, "isolation": null,   // null is the session's own
    "count": { "low": 4, "likely": 5, "high": 6, "mean": 5.1 }, "share": 0.98,  // share: of the plays it ran in
    "reads": ["roles whose answers it is given"], "after": ["the roles it waits for"],
    "prompt": "the prompt's fixed words, with … for what differs", "words": 1176, "chars": { "low": 0, "likely": 0, "high": 0 },   // chars: a whole prompt's length while every answer in it is a short mark, so a real one is longer
    "answers": ["fields"] | "prose"
  }],
  "unknowns": [{ "name": "search:*.results.length", "kind": "list|yes|one of|number", "assumed": [4, 6], "bound": "the script's own words" | null, "drives": 0.34, "gives": [[4, 102], [5, 107], [6, 112]] }],   // drives: its share of the count's spread; gives: the count at each of its values, with the others at their likely one
  "sights": [{ "kind": "same prompt|unread answer|unread part|no limit|no shared start|needless wait|falls over", "saw": "one plain sentence", "roles": ["…"] }],
  "asks": ["the args the script reads"], "missing": ["child workflows whose scripts were not given"],
  "stops": "why plays ended early, and how many" | null
}
```

## 7. `record`: what this person's own record says

What `host.record()` gives, read from the app's store by `kit/engine/estimates/BoardRecord.swift`. Null where there is none, and then the rates are everybody's and no figure is a share of a week.

```jsonc
{
  "agents": [{ "model": "opus-5-6", "effort": "high", "type": "general-purpose", "ended": 1798761600,   // one for each agent that has ended with an answer and was heard whole, with its steps
               "requests": 16, "steps": 30, "start": 31000, "last": 97000, "cached": 0.25, "written5m": 74000, "written1h": 0, "output": 21000, "lastOutput": 1800, "brief": 2400 }],   // the head of rates.mjs says each
  "week": [{ "of": "Studio", "fable": 1.3, "opus": 1.2, "sonnet": 0.9, "haiku": 1.2 }],   // for each Claude account the person sees, by its name, the session's own first: the units that one percent of its week buys on each model. A model is left out when too little of its work is on record there
  "halfUntil": "2027-01-31T00:00:00Z",             // until when the provider counts use by half, when that is in the figures
  "account": {                                     // the account that the asking session runs on. Left out when nobody knows it, or the person hid it
    "name": "Studio", "now": 1798761600000,        // milliseconds, as the two below
    "session": { "left": 62, "resets": 1798770000000, "perWeek": 5 },   // the five-hour window: percent left, and how many of its points go with one point of the week, left out while that is not known
    "week": { "left": 48, "resets": 1799100000000 },
    "own": { "model": "fable", "left": 30, "perWeek": 2 }   // a limit that one model has for itself
  }
}
```

`host.takes(words)` says what a launch of agents takes, in the words of `qota usage <words>`, and null where there is no record. The call `workflow` asks it for the agents of a script.
