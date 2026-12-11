"""The deciding logic of qfv deck: a pure function of the window samples, the app's report lines, the times of the steps and
the reads of the panes. It reads no file, runs no program and touches nothing of the Mac. qfv-deck runs the steps and calls
`judge`, and qfv-deck-selftest runs `judge` on worlds written by hand.

Lists and lines, as qfv-deck gathers them:
  samples  one per 50 ms from qfv-windows: {"t": ms since 1970, "front": {"pid", "bundle"}, "windows": [{"n", "pid", "layer",
           "bounds": [x, y, w, h] from the top left of the primary screen, "alpha"}]}, the front window first.
  report   the lane app's lines (app/deck/holder/Report.swift): `start`, `decks` and `held`, each with `t`.
  steps    each step that was done: {"issue", "done", "hold": ms, "looks": [...]}; `move` has `by`, `quiet` has the minute's
           `begin`, `end`, `cpu0` and `cpu1` (the whole app's CPU seconds, which the check prints and does not judge), and
           `capture` has what `tools/panes --capture` said. A `held` line's `reads.cpu` is the app's CPU seconds inside the
           reads of panes, which the check judges.
  look     one read of the window's panes by tools/panes, as {"t": ms when the read ended, "error": text or None, "panes":
           [{"bounds", "cell": [x, y, w, h], "lines": count, "rows": {first, last, rule, namesEnd, timesBegin} or None}]}.
  ctx      app (the lane app's pid), iterm (the window's number), height (the primary screen's), grid (the Deck's grid, from
           design/tokens.json: pad, gap, card width, card height and steps).
"""

TOLERANCE = 1.0  # points: the frame is held to whole points
FLOATING = 3  # the window layer of a floating panel
WITHIN = 1000  # ms
LEAVES = 250  # ms: how soon after a change of tab the Deck has left
ITERM, FINDER = "com.googlecode.iterm2", "com.apple.finder"
MOVE = (70, 50)  # how far the window moves, right and down
HOLD = 1500  # ms each step is watched after it is done
CPU_SHARE = 0.01  # of one core, over the quiet minute, for the app's time inside the reads of panes
MINUTE = 55_000  # ms: the least a quiet minute lasts
SHOWING = 0.95  # of the held lines of the minute that must hold the Deck, shown
DRAIN = 500  # ms: a stretch with no Deck held is read from this long after it began

N_APPEAR = "the Deck appears within 1 s of the first agent"
N_PANE = "the Deck lies on its session's pane, and not on its window"
N_CARDS3 = "the page reports three cards"
N_CARDS6 = "the page reports six cards"
PLACES = [("rest", "rest", "at rest with three agents, the Deck lies on the rows"),
          ("move", "move", "after the move, the Deck lies on the rows"),
          ("resize", "resize", "after the resize, the Deck lies on the rows"),
          ("six", "six", "with three agents becoming six, the Deck lies on the rows, and the rows grow"),
          ("split", "split", "after the split, the Deck lies on the rows, on the session's pane"),
          ("tab", "tabback", "after the change of tab and back, the Deck lies on the rows"),
          ("font", "font", "after the font change of the session, the Deck lies on the rows"),
          ("restore", "restore", "after the restore of the window, the Deck lies on the rows")]
N_MOVE = "the Deck moves with the window, by the same distance, within 1 s"
N_TABOUT = "a change of tab takes the Deck off the screen within 250 ms, and it stays off"
N_TABBACK = "the return to the tab brings the Deck back within 1 s"
N_FINDER = "with Finder active, the Deck stays just above its window"
N_BACK = "with iTerm2 active again, the Deck is back over its window, floating or just above it"
N_MIN = "a minimized window takes the Deck off the screen within 1 s"
N_RESTORE = "a restored window brings the Deck back within 1 s"
N_END = "the Deck is gone within 1 s of the session's end"
N_FRONT = "the lane's app is never the frontmost app"
N_KEY = "no Deck is ever the key window"
N_CPU = "at rest for a minute, with the Deck showing and three agents streaming, the reads of panes take under 1 percent of a core"
N_NOREAD = "no pane is read while no Deck is held"
N_CAPTURE = "the pane's lines with six agents were captured, with no home path"
NAMES = [N_APPEAR, N_PANE, N_CARDS3, N_CARDS6, *[name for _, _, name in PLACES], N_MOVE, N_TABOUT, N_TABBACK, N_FINDER, N_BACK,
         N_MIN, N_RESTORE, N_END, N_FRONT, N_KEY, N_CPU, N_NOREAD, N_CAPTURE]


def cocoa(bounds, height):
    """A frame from the window list (origin top left of the primary screen) as Cocoa has it (origin bottom left)."""
    x, y, w, h = bounds
    return [x, height - y - h, w, h]


def close(a, b, tol=TOLERANCE):
    return all(abs(p - q) <= tol for p, q in zip(a, b))


def deck_of(sample, app):
    """The Deck in a sample: a window the lane's app owns, at layer 0 or the floating layer, that shows."""
    for w in sample["windows"]:
        if w["pid"] == app and w["layer"] in (0, FLOATING) and w["alpha"] > 0.01 and w["bounds"][2] >= 50 and w["bounds"][3] >= 50:
            return w
    return None


def place(sample, number):
    """The index of a window in the window server's order, the front window first, or None when it is not on screen."""
    for i, w in enumerate(sample["windows"]):
        if w["n"] == number:
            return i
    return None


def window_of(sample, number):
    i = place(sample, number)
    return None if i is None else sample["windows"][i]


def just_above(sample, number, app):
    """The next window in front of the window's place is the Deck."""
    deck, i = deck_of(sample, app), place(sample, number)
    return deck is not None and i is not None and place(sample, deck["n"]) == i - 1


def over(sample, number, app):
    """The Deck floats, or sits just above the window."""
    deck = deck_of(sample, app)
    return deck is not None and place(sample, number) is not None and (deck["layer"] == FLOATING or just_above(sample, number, app))


def before(samples, t):
    """The last sample at or before t."""
    found = None
    for s in samples:
        if s["t"] > t:
            break
        found = s
    return found


def first(samples, pred, since, until=None):
    for s in samples:
        if s["t"] >= since and (until is None or s["t"] <= until) and pred(s):
            return s
    return None


def lines(report, kind):
    return [r for r in report if r.get("kind") == kind]


def first_agent(report):
    """The time of the first `decks` line in which a session has cards, and that session."""
    for r in lines(report, "decks"):
        for d in r["decks"]:
            if d["cards"] > 0:
                return r["t"], d["session"]
    return None, None


def session_end(report, session):
    """The time of the first `decks` line after the session had cards that no longer has the session."""
    began, _ = first_agent(report)
    for r in lines(report, "decks"):
        if began is not None and r["t"] > began and all(d["session"] != session for d in r["decks"]):
            return r["t"]
    return None


def held_of(report, number):
    """Each held line's Deck over the window, with the line's time."""
    return [(r["t"], x) for r in lines(report, "held") for x in r["decks"] if x["window"] == number]


def cards_at(report, number, t):
    """The cards the page of the window's Deck reported in the last held line at or before t."""
    found = None
    for at, x in held_of(report, number):
        if at > t:
            break
        if x["cards"] is not None:
            found = x["cards"]
    return found


def corners(count, grid):
    """The smallest rectangles of the Deck for `count` cards: one for each exact shape of the grid's step, from one column to
    one row, each as (width, height), at the card that still says its name (deck/grid.js: smallestRects)."""
    step = next((s for s in grid["steps"] if s >= count), grid["steps"][-1])
    return [(2 * grid["pad"] + c * grid["width"] + (c - 1) * grid["gap"], 2 * grid["pad"] + (step // c) * grid["height"] + (step // c - 1) * grid["gap"])
            for c in range(1, step + 1) if step % c == 0]


def pane_of(look):
    """The pane of a look that holds the agent rows, or the first pane when none does, or None."""
    panes = look.get("panes") or []
    return next((p for p in panes if p.get("rows")), panes[0] if panes else None)


def lies_on_rows(look, samples, report, ctx):
    """Whether the Deck lies on the rows in one look, and what was seen. The Deck is in the sample at the read, from the
    window list. It lies on the rows when its right edge is the pane's, its bottom is the bottom of the rows' last row, its
    top is at or above the main row's top, and its left edge is at or right of two cells past the names. Two exceptions hold,
    in the order that `Home.frame` says the room gives way: the Deck may reach left over the names when no shape of its cards is
    both as narrow as the room right of the names and as short as the room from the rule to the last row, and it may
    cover the rule and the line typed on when no shape is as short as that room."""
    if look.get("error"):
        return False, look["error"]
    pane = pane_of(look)
    if pane is None:
        return False, "the reader of panes gave no pane of the window"
    rows = pane.get("rows")
    if not rows:
        return False, f"no agent rows were found in the pane's {pane['lines']} lines"
    s = before(samples, look["t"])
    deck = deck_of(s, ctx["app"]) if s else None
    if deck is None:
        return False, "no Deck was on the window list at the read"
    count = cards_at(report, ctx["iterm"], look["t"])
    if count is None:
        return False, "no held line gave the page's cards"
    bx, by, bw, bh = pane["bounds"]
    cx, cy, cw, ch = pane["cell"]

    def top(line):
        return cy + line * ch

    dx, dy, dw, dh = deck["bounds"]
    right, bottom, main = bx + bw, top(rows["last"] + 1), top(rows["first"])
    rule = top(rows["rule"] + 1)  # the bottom of the prompt's lower rule: the Deck stays under it
    names = cx + (rows["namesEnd"] + 2) * cw
    room, tallest = max(right - names, 1), bottom - rule
    shapes = corners(count, ctx["grid"])
    covers_rule = not any(h <= tallest for _, h in shapes)
    reaches_left = not any(w <= room and h <= tallest for w, h in shapes)
    bad = []
    if abs(dx + dw - right) > TOLERANCE:
        bad.append(f"its right edge {dx + dw:.1f} is not the pane's {right:.1f}")
    if abs(dy + dh - bottom) > TOLERANCE:
        bad.append(f"its bottom {dy + dh:.1f} is not the last row's bottom {bottom:.1f}")
    if dy > main + TOLERANCE:
        bad.append(f"its top {dy:.1f} is below the main row's top {main:.1f}")
    if dy < rule - TOLERANCE and not covers_rule:
        bad.append(f"its top {dy:.1f} is above the rule's bottom {rule:.1f}, which covers the line typed on, and a shape of {count} cards is short enough")
    if dx < names - TOLERANCE and not reaches_left:
        bad.append(f"its left edge {dx:.1f} is left of two cells past the names, {names:.1f}, and a shape of {count} cards fits the room")
    seen = f"the Deck x {dx:.1f}..{dx + dw:.1f}, y {dy:.1f}..{dy + dh:.1f}; the rows' main top {main:.1f}, bottom {bottom:.1f}, names to {names:.1f}, pane right {right:.1f}, {count} cards"
    return not bad, seen if not bad else "; ".join(bad) + f" ({seen})"


def judge(samples, report, steps, ctx):
    """Each check's name, whether it holds, and what was seen. ctx: app (the lane app's pid), iterm (the window's number),
    height (the primary screen's), grid. steps: as the head says; a step that was not done is missing."""
    app, number = ctx["app"], ctx["iterm"]
    out = []

    def add(name, ok, why):
        out.append((name, bool(ok), why))

    t0, session = first_agent(report)
    seen = first(samples, lambda s: deck_of(s, app) is not None, 0)
    if t0 is None:
        add(N_APPEAR, False, "no `decks` line of the report has an agent" if lines(report, "decks") else "the report holds no `decks` line")
    elif seen is None:
        add(N_APPEAR, False, f"the first agent was at {t0}, and no Deck was ever on the window list")
    else:
        late = seen["t"] - t0
        add(N_APPEAR, 0 <= late <= WITHIN, f"the first agent at {t0 % 1000000} ms, the Deck on the list {late} ms {'after' if late >= 0 else 'before'} it")
    held = held_of(report, number)
    kinds = sorted({(x.get("over"), x.get("shown")) for _, x in held}, key=str)
    add(N_PANE, ("pane", True) in kinds, f"the held lines for window {number} said (over, shown) {kinds or 'never'}")
    counts = sorted({x["cards"] for _, x in held if x["cards"] is not None})
    add(N_CARDS3, 3 in counts, f"the held lines for window {number} said cards {counts or 'never'}")
    add(N_CARDS6, 6 in counts, f"the held lines for window {number} said cards {counts or 'never'}")

    previous = None  # the pane of the last look of the step before
    for key, at, name in PLACES:
        st = steps.get(at)
        if not st or not st.get("looks"):
            add(name, False, "the step was not done" if not st else "the step was done and nothing was read of the panes")
            continue
        results = [lies_on_rows(look, samples, report, ctx) for look in st["looks"]]
        ok, why = results[-1]
        last = pane_of(st["looks"][-1])
        if len(results) > 1:
            why += f"; {len(results)} looks, the first {'held' if results[0][0] else 'did not hold'}"
        if ok and key == "resize" and previous and close(last["bounds"][2:], previous["bounds"][2:], 1.5):
            ok, why = False, f"the resize left the pane {last['bounds'][2:]} as it was, so it held nothing"
        if ok and key == "split" and len(st["looks"][-1]["panes"]) < 2:
            ok, why = False, "the window holds one pane after the split, so it held nothing"
        if ok and key == "font" and previous and close(last["cell"][2:], previous["cell"][2:], 0.5):
            ok, why = False, f"the font change left the cell {last['cell'][2:]} as it was, so it held nothing"
        if ok and key == "six":
            grown = previous and last["rows"]["last"] - last["rows"]["first"] > previous["rows"]["last"] - previous["rows"]["first"]
            if not grown:
                ok, why = False, "the rows did not grow with the three new agents"
            if cards_at(report, number, st["looks"][-1]["t"]) != 6:
                ok, why = False, why + "; the page did not say six cards at the read"
        add(name, ok, why)
        if last is not None and last.get("rows"):
            previous = last

    m = steps.get("move")
    b = m and before(samples, m["issue"])
    if not m or b is None or deck_of(b, app) is None or window_of(b, number) is None:
        add(N_MOVE, False, "the step was not done or had no Deck to start from")
    else:
        dx, dy = m["by"]
        w0, d0 = window_of(b, number)["bounds"], deck_of(b, app)["bounds"]
        w1, d1 = [w0[0] + dx, w0[1] + dy, w0[2], w0[3]], [d0[0] + dx, d0[1] + dy, d0[2], d0[3]]
        moved = first(samples, lambda s: window_of(s, number) is not None and close(window_of(s, number)["bounds"], w1), m["issue"])
        hit = first(samples, lambda s: window_of(s, number) is not None and deck_of(s, app) is not None
                    and close(window_of(s, number)["bounds"], w1) and close(deck_of(s, app)["bounds"], d1), m["issue"])
        if moved is None:
            add(N_MOVE, False, f"the window never moved by {dx}, {dy}")
        elif hit is None:
            last = deck_of(samples[-1], app)
            add(N_MOVE, False, f"the window moved by {dx}, {dy} at {moved['t'] - m['done']} ms; the Deck should be at {d1} and was never there, it was last at {last['bounds'] if last else 'nowhere'}")
        else:
            late = hit["t"] - m["done"]
            add(N_MOVE, late <= WITHIN, f"the window and the Deck were both {dx}, {dy} on {late} ms after the move was done")

    out_, back = steps.get("tabout"), steps.get("tabback")
    if not out_ or not back:
        add(N_TABOUT, False, "the step was not done")
        add(N_TABBACK, False, "the step was not done")
    else:
        gone = first(samples, lambda s: deck_of(s, app) is None, out_["issue"])
        if gone is None:
            add(N_TABOUT, False, "the Deck never left the window list")
        else:
            late = gone["t"] - out_["done"]
            again = first(samples, lambda s: deck_of(s, app) is not None, gone["t"], back["issue"])
            add(N_TABOUT, late <= LEAVES and again is None,
                f"the Deck left the list {late} ms after the change of tab returned" + ("" if again is None else f", and was on it again {again['t'] - gone['t']} ms later, before the return"))
        hit = first(samples, lambda s: deck_of(s, app) is not None, back["issue"])
        if hit is None:
            add(N_TABBACK, False, "the Deck never came back to the window list")
        else:
            late = hit["t"] - back["done"]
            add(N_TABBACK, late <= WITHIN, f"the Deck was on the list {late} ms after the return to the tab returned")

    for name, key, bundle, test, word in ((N_FINDER, "finder", FINDER, just_above, "just above its window"),
                                         (N_BACK, "back", ITERM, over, "over its window")):
        st = steps.get(key)
        if not st:
            add(name, False, "the step was not done")
            continue
        ok = lambda s: s["front"]["bundle"] == bundle and test(s, number, app)
        hit = first(samples, ok, st["issue"], st["done"] + WITHIN)
        if hit is None:
            fronts = sorted({s["front"]["bundle"] for s in samples if st["issue"] <= s["t"] <= st["hold"]})
            d = before(samples, st["hold"])
            add(name, False, f"no sample within 1 s of the step has {bundle} in front and the Deck {word}; the frontmost apps were {fronts}; "
                f"at the end the Deck was {'on layer ' + str(deck_of(d, app)['layer']) + ' at place ' + str(place(d, deck_of(d, app)['n'])) if d and deck_of(d, app) else 'absent'} and the window at place {place(d, number) if d else None}")
        else:
            later = [s for s in samples if hit["t"] <= s["t"] <= st["hold"] and not ok(s)]
            add(name, not later, f"{bundle} in front and the Deck {word} from {hit['t'] - st['done']} ms after the step" +
                ("" if not later else f", until {later[0]['t'] - st['done']} ms, when it was not"))
    for name, key, on in ((N_MIN, "minimize", False), (N_RESTORE, "restore", True)):
        st = steps.get(key)
        if not st:
            add(name, False, "the step was not done")
            continue
        want = lambda s: (deck_of(s, app) is not None and place(s, number) is not None) if on else (deck_of(s, app) is None and place(s, number) is None)
        hit = first(samples, want, st["issue"])
        if hit is None:
            add(name, False, f"the Deck and the window never {'came back to' if on else 'left'} the window list")
        else:
            late = hit["t"] - st["done"]
            add(name, late <= WITHIN, f"the Deck and the window {'were back on' if on else 'were off'} the list {late} ms after the step was done")
    end = session_end(report, session) if session else None
    if end is None:
        add(N_END, False, "no `decks` line without the session followed its agents")
    else:
        after = [s for s in samples if s["t"] >= end]
        last = max((i for i, s in enumerate(samples) if deck_of(s, app) is not None), default=-1)
        gone = samples[last + 1] if 0 <= last + 1 < len(samples) else None
        if not after or deck_of(samples[-1], app) is not None:
            add(N_END, False, f"the session ended at {end % 1000000} ms and the Deck was still on the list at the last sample")
        else:
            late = gone["t"] - end if gone else None
            add(N_END, late is not None and 0 <= late <= WITHIN, f"the session's line left at {end % 1000000} ms, the Deck left the list for good {late} ms after")
    front = [s["t"] for s in samples if s["front"]["pid"] == app]
    add(N_FRONT, not front, f"{len(samples)} samples, none with the lane's app in front" if not front else f"the lane's app was in front in {len(front)} samples, the first at {front[0] % 1000000} ms")
    every = [x for r in lines(report, "held") for x in r["decks"]]
    keys = [x for x in every if x["key"]]
    add(N_KEY, every and not keys, "no held line ever held a Deck" if not every else f"{len(every)} Decks held in {len(lines(report, 'held'))} lines, {len(keys)} of them key")

    q = steps.get("quiet")
    if not q:
        add(N_CPU, False, "the minute was not taken")
    else:
        span = q["end"] - q["begin"]
        inside = [r for r in lines(report, "held") if q["begin"] <= r["t"] <= q["end"]]
        showing = [r for r in inside if any(x["window"] == number and x["shown"] and x["cards"] == 3 for x in r["decks"])]
        share = (q["cpu1"] - q["cpu0"]) / (span / 1000) if span > 0 else None
        timed = [r for r in lines(report, "held") if "cpu" in r.get("reads", {})]
        at_begin = [r for r in timed if r["t"] <= q["begin"]]
        at_end = [r for r in timed if r["t"] <= q["end"]]
        whole = f"the whole app used {q['cpu1'] - q['cpu0']:.2f} s, {share * 100:.2f} percent of a core" if share is not None else ""
        if span < MINUTE or share is None:
            add(N_CPU, False, f"the minute lasted {span} ms, and the least is {MINUTE}")
        elif not inside or len(showing) < SHOWING * len(inside):
            add(N_CPU, False, f"the Deck showed three cards in {len(showing)} of {len(inside)} held lines of the minute, so it was not at rest with the Deck showing")
        elif not at_begin or not at_end:
            add(N_CPU, False, f"no held line of the report says the CPU time of its reads: the app's build is not this phase's; {whole}")
        else:
            spent = at_end[-1]["reads"]["cpu"] - at_begin[-1]["reads"]["cpu"]
            count = at_end[-1]["reads"]["panes"] - at_begin[-1]["reads"]["panes"]
            reads_share = spent / (span / 1000)
            add(N_CPU, reads_share < CPU_SHARE, f"{count} reads of panes took {spent:.3f} s of CPU in {span / 1000:.1f} s: "
                f"{reads_share * 100:.2f} percent of a core. Not judged: {whole}")
    # The stretches with no Deck held, each from half a second after it began, which lets a read that was under way finish.
    reads = [(r["t"], r["reads"]["panes"], bool(r["decks"])) for r in lines(report, "held") if "reads" in r]
    runs, run = [], []
    for item in reads + [(None, None, True)]:
        if not item[2]:
            run.append(item)
        elif run:
            runs.append([x for x in run if x[0] >= run[0][0] + DRAIN])
            run = []
    runs = [r for r in runs if len(r) > 1]
    grown = [(r[0][0], r[0][1], r[-1][1]) for r in runs if r[-1][1] > r[0][1]]
    longest = max((r[-1][0] - r[0][0] for r in runs), default=0)
    if not reads:
        add(N_NOREAD, False, "no held line of the report says its reads: the app's build is not this phase's")
    elif longest < 1000:
        add(N_NOREAD, False, f"no stretch of a second with no Deck held was reported, the longest was {longest} ms")
    else:
        add(N_NOREAD, not grown, f"{len(runs)} stretches with no Deck held, the longest {longest} ms, and the panes' reads grew in {len(grown)}" +
            ("" if not grown else f", first at {grown[0][0] % 1000000} ms, from {grown[0][1]} to {grown[0][2]}"))
    c = steps.get("capture")
    if not c:
        add(N_CAPTURE, False, "the step was not done")
    else:
        add(N_CAPTURE, c.get("ok") and c.get("lines", 0) > 0 and not c.get("home"), c.get("why", "no word"))
    return out
