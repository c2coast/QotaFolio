"""The selftest of qfv deck: `judge` on worlds written by hand, a good run and a good run with one thing altered, with a pass
and a fail for each check. It touches nothing of the Mac. `qfv-deck --selftest` runs it.

A world is the window list, the report and the steps as a correct run would give them, in ms after T0. The window and its panes
are in the window list's space: points from the top left of the primary screen, 1080 tall. The Deck in a world lies where
`deck_model` says, which is the rule of Home for a pane worked out once more in Python, and one case is worked out by hand.
"""

j = None  # the judge's module, which `selftest` is given
APP, IT, FI, WIN, DECK, H = 200, 100, 300, 50, 60, 1080
T0 = 1_700_000_000_000
GRID = {"pad": 8, "gap": 8, "width": 92, "height": 46, "steps": [3, 5, 8, 10, 12, 15, 18, 20]}
# The times of the steps, ms after T0. A step is done 300 ms after it is issued, except where said.
E = dict(first=3000, begin=4000, quiet_end=64000, move=65000, resize=68000, six=71000, split=76000, tabout=79000, tabback=81000,
         font=84000, finder=87000, back=89000, minimize=91000, restore=93000, end=97000, stop=100000)
AGENTS_SIX = 1500  # ms after the signal that the three new agents show


def deck_model(pane, rows, count, smallest):
    """Home for a pane (app/deck/window/PaneHome.swift), in the window list's space: a Deck's [x, y, w, h]."""
    bx, by, bw, bh = pane["bounds"]
    cx, cy, cw, ch = pane["cell"]
    right, bottom, main, rule = bx + bw, cy + (rows["last"] + 1) * ch, cy + rows["first"] * ch, cy + (rows["rule"] + 1) * ch
    room_w, room_h, tallest = max(right - (cx + (rows["namesEnd"] + 2) * cw), 1), bottom - main, bottom - rule
    fit = [c for c in smallest if c[0] <= room_w]
    if fit and max(room_h, fit[-1][1]) <= tallest:
        w, h = room_w, max(room_h, fit[-1][1])
    else:
        short = next((c for c in smallest if c[1] <= tallest), smallest[-1])
        w, h = max(room_w, short[0]), max(room_h, short[1])
    return [right - w, bottom - h, w, h]


def corners(count):
    """The smallest rectangles of a step of the grid, narrowest first, worked from the tokens: 16 + 92c + 8(c - 1) wide."""
    step = next(s for s in GRID["steps"] if s >= count)
    return sorted((16 + 92 * c + 8 * (c - 1), 16 + 46 * (step // c) + 8 * (step // c - 1)) for c in range(1, step + 1) if step % c == 0)


def geometry(t, knobs):
    """The window, its panes and the rows at time t: base, moved, resized, with six agents, split, and with a larger font."""
    moved, resized, six, split, font = t >= E["move"] + 300, t >= E["resize"] + 300, t >= E["six"] + AGENTS_SIX, t >= E["split"] + 400, t >= E["font"] + 100
    if knobs.get("font_stuck"):
        font = False
    wx, wy, ww, wh = 200 + (70 if moved else 0), 100 + (50 if moved else 0), 760 if resized else 900, 520 if resized else 600
    cell = [wx + 5, wy + 30, 11 if font else 9, 24 if font else 20]
    width = ww // 2 - 12 if split and not knobs.get("no_split") else ww
    pane = {"bounds": [wx, wy + 30, width, wh - 30], "cell": cell, "lines": (wh - 30) // cell[3], "focus": True}
    count = 6 if six else 3
    grown = six and not knobs.get("no_growth")
    # The rows: the last line of the pane is the last row. 3 agents: main and 3 rows. 6 agents: main, 5 rows and "more".
    last = pane["lines"] - 3 if not font else pane["lines"] - 4
    span = 6 if grown else 3
    rows = {"first": last - span, "last": last, "rule": last - span - 4, "namesEnd": 24 if split else 34, "timesBegin": 60}
    if knobs.get("no_rows"):
        rows = None
    pane["rows"] = rows
    panes = [pane]
    if split and not knobs.get("no_split"):
        panes.append({"bounds": [wx + width + 4, wy + 30, width, wh - 30], "cell": cell, "lines": pane["lines"], "focus": False, "rows": None})
    return {"window": [wx, wy, ww, wh], "panes": panes, "count": count, "rows": rows}


def deck_at(t, knobs, follow):
    g = geometry(t - follow, knobs)
    if g["rows"] is None:
        return None
    d = deck_model(g["panes"][0], g["rows"], g["count"], corners(g["count"]))
    for name, (lo, hi, shift) in (knobs.get("wrong") or {}).items():
        if lo <= t < hi:
            d = [d[0] + shift[0], d[1] + shift[1], d[2] + shift[2], d[3] + shift[3]]
    return d


def world(follow=100, late=300, key=False, front_app=False, end_late=300, minimize_late=200, gone_for_good=True, cover_wrong=False,
          early=False, leaves_early=False, held_window=WIN, over="pane", tab_late=100, tab_flap=False, tab_back_late=500, cpu=0.3,
          read_cpu=0.1, minute=60000, reads_grow=False, capture=None, six_cards=6, **knobs):
    """A correct run as the window list, the report and the steps would show it, with one thing altered."""
    appear = E["first"] + late
    samples, report = [], []
    away = (E["tabout"] + 300 + tab_late, E["tabback"] + 300 + tab_back_late)  # the Deck is off the list in this span

    for t in range(0, E["stop"], 50):
        deck = deck_at(t, knobs, follow)
        g = geometry(t, knobs)
        window_off = E["minimize"] + 300 <= t < E["restore"] + 300
        deck_off = E["minimize"] + 300 + minimize_late <= t < E["restore"] + 400 or away[0] <= t < away[1]
        if tab_flap and away[0] + 400 <= t < away[0] + 500:
            deck_off = False
        covered = E["finder"] + 300 <= t < E["back"] + 300
        gone = (t >= E["end"] + end_late and gone_for_good) or (leaves_early and t >= E["restore"] + 1000)
        bundle, pid = (j.FINDER, FI) if covered else (j.ITERM, IT)
        if front_app and 5000 <= t < 5100:
            bundle, pid = "net.c2coast.QotaFolio.dev.verify", APP
        windows = [{"n": 1, "pid": 9, "layer": 25, "bounds": [0, 0, 1920, 24], "alpha": 1},
                   {"n": 2, "pid": APP, "layer": 25, "bounds": [900, 0, 30, 24], "alpha": 1}]
        shows = (t >= appear or (early and 1000 <= t < 1500)) and not deck_off and not gone and deck is not None
        if shows:
            windows.append({"n": DECK, "pid": APP, "layer": 0 if covered else j.FLOATING, "bounds": deck, "alpha": 1})
            if covered and cover_wrong:
                windows.append({"n": 70, "pid": FI, "layer": 0, "bounds": [0, 0, 500, 500], "alpha": 1})
        if not window_off:
            windows.append({"n": WIN, "pid": IT, "layer": 0, "bounds": g["window"], "alpha": 1})
        samples.append({"t": T0 + t, "front": {"pid": pid, "bundle": bundle}, "windows": windows})

    cards = lambda t: None if t < appear + 200 else six_cards if t >= E["six"] + AGENTS_SIX + 200 else 3
    report = [{"t": T0, "kind": "start", "panes": True},
              {"t": T0 + 1000, "kind": "decks", "decks": [{"session": "s1", "cards": 0}]},
              {"t": T0 + E["first"], "kind": "decks", "decks": [{"session": "s1", "cards": 3}]},
              {"t": T0 + E["six"] + AGENTS_SIX, "kind": "decks", "decks": [{"session": "s1", "cards": 6}]},
              {"t": T0 + E["end"], "kind": "decks", "decks": []}]
    reads = 0
    for t in range(0, E["stop"], 100):
        held = t >= appear and not (t >= E["end"] + end_late and gone_for_good)
        if held:
            reads += 1 if reads_grow or t % 250 == 0 else 0
        elif reads_grow and t > E["end"]:
            reads += 1
        shown = any(w["pid"] == APP and w["layer"] != 25 for w in samples[t // 50]["windows"])
        decks = [{"window": held_window, "over": over, "session": "s1", "frame": [0, 0, 1, 1], "shown": shown, "cards": cards(t), "key": key}] if held else []
        # The reads' CPU seconds grow evenly through the quiet minute, to `read_cpu` at its end.
        spent = read_cpu * min(max(t - E["begin"], 0), minute) / minute
        report.append({"t": T0 + t, "kind": "held", "decks": decks, "reads": {"focused": 1, "panes": reads, "cpu": spent}})

    def looks(done, delay=1500):
        out = []
        for later in (delay, delay + 600):
            t = done + later
            g = geometry(t, knobs)
            panes = [{**p, "rows": None} for p in g["panes"]] if knobs.get("looks_no_rows") else g["panes"]
            out.append({"t": T0 + t, "error": None, "panes": panes})
        return out

    def step(key, extra=None, issue=None):
        at = E[key] if issue is None else issue
        return {"issue": T0 + at, "done": T0 + at + 300, "hold": T0 + at + 300 + 1500, **(extra or {})}

    steps = {"rest": {"issue": T0 + E["first"], "done": T0 + E["begin"], "looks": looks(max(E["begin"], appear + 600), 0)[:1]},
             "quiet": {"begin": T0 + E["begin"], "end": T0 + E["begin"] + minute, "cpu0": 1.0, "cpu1": 1.0 + cpu},
             "move": step("move", {"by": j.MOVE, "looks": looks(E["move"] + 300)}),
             "resize": step("resize", {"looks": looks(E["resize"] + 300)}),
             "six": step("six", {"looks": looks(E["six"] + AGENTS_SIX)}),
             "split": step("split", {"looks": looks(E["split"] + 400)}),
             "tabout": step("tabout"),
             "tabback": step("tabback", {"looks": looks(E["tabback"] + 300)}),
             "font": step("font", {"looks": looks(E["font"] + 100)}),
             "finder": step("finder"), "back": step("back"), "minimize": step("minimize"),
             "restore": step("restore", {"looks": looks(E["restore"] + 300)}),
             "capture": capture or {"ok": True, "lines": 40, "home": False, "why": "40 lines written, 6 agent rows, no home path"}}
    return samples, report, steps


def selftest(judge_module):
    global j
    j = judge_module
    place = {key: name for key, _, name in j.PLACES}
    N = {"appear": j.N_APPEAR, "pane": j.N_PANE, "cards3": j.N_CARDS3, "cards6": j.N_CARDS6, "move": j.N_MOVE, "tabout": j.N_TABOUT,
         "tabback": j.N_TABBACK, "finder": j.N_FINDER, "back": j.N_BACK, "min": j.N_MIN, "restore": j.N_RESTORE, "end": j.N_END,
         "front": j.N_FRONT, "key": j.N_KEY, "cpu": j.N_CPU, "noread": j.N_NOREAD, "capture": j.N_CAPTURE}

    def wrong(step, shift, **dim):
        lo = {"rest": E["first"], "move": E["move"], "resize": E["resize"], "six": E["six"], "split": E["split"], "tab": E["tabback"],
              "font": E["font"], "restore": E["restore"]}[step]
        return {"wrong": {step: (lo + 600, lo + 4000, shift)}}

    cases = [
        ("a good run", {}, set()),
        ("a Deck 2 points below the rows' last row at rest", wrong("rest", (0, 2, 0, 0)), {place["rest"]}),
        ("a Deck 1 point below the rows' last row at rest", wrong("rest", (0, 1, 0, 0)), set()),
        ("a Deck 2 points left of the pane's right edge after the move", wrong("move", (-2, 0, 0, 0)), {place["move"]}),
        ("a Deck that covers the names after the resize", wrong("resize", (-200, 0, 200, 0)), {place["resize"]}),
        ("a Deck 30 points under the main row's top after the six", wrong("six", (0, 30, 0, -30)), {place["six"]}),
        ("a Deck that is the whole height of the pane after the six", wrong("six", (0, -150, 0, 150)), {place["six"]}),
        ("a Deck still at the unsplit place after the split", wrong("split", (392, 0, 0, 0)), {place["split"]}),
        ("a Deck 2 points below the last row after the tab", wrong("tab", (0, 2, 0, 0)), {place["tab"]}),
        ("a Deck 3 points left of the pane's right edge after the font change", wrong("font", (3, 0, 0, 0)), {place["font"]}),
        ("a Deck 2 points off after the restore", wrong("restore", (0, 2, 0, 0)), {place["restore"]}),
        ("a window that holds one pane after the split", {"no_split": True}, {place["split"]}),
        ("a font change that changes no cell", {"font_stuck": True}, {place["font"]}),
        ("rows that do not grow with three more agents", {"no_growth": True}, {place["six"]}),
        ("a page that says only three cards after the six", {"six_cards": 3}, {N["cards6"], place["six"], place["split"], place["tab"]}),
        ("a pane whose lines hold no agent rows", {"looks_no_rows": True}, {name for _, _, name in j.PLACES}),
        ("a Deck over its window, not its pane", {"over": "window"}, {N["pane"]}),
        ("held lines that name another window", {"held_window": DECK}, {N["cards3"], N["cards6"], N["pane"], N["cpu"], *[n for _, _, n in j.PLACES]}),
        ("a Deck that comes 1.4 s late", {"late": 1400}, {N["appear"]}),
        ("a Deck that comes 0.9 s late", {"late": 900}, set()),
        ("a Deck that is the key window", {"key": True}, {N["key"]}),
        ("the lane's app in front for a moment", {"front_app": True}, {N["front"]}),
        ("a Deck that never follows the window", {"follow": 10 ** 9}, {N["move"], place["move"], place["resize"], place["six"], place["split"], place["tab"], place["font"], place["restore"]}),
        ("a Deck that follows 1.2 s late", {"follow": 1200}, {N["move"]}),
        ("a Deck that stays 1.4 s after the minimize", {"minimize_late": 1400}, {N["min"]}),
        ("a Deck that stays after the session's end", {"gone_for_good": False}, {N["end"]}),
        ("a Deck that leaves 1.4 s after the session's end", {"end_late": 1400}, {N["end"]}),
        ("a Finder window between the Deck and its window", {"cover_wrong": True}, {N["finder"]}),
        ("a Deck on the list before the first agent", {"early": True}, {N["appear"]}),
        ("a Deck that leaves before the session's end", {"leaves_early": True}, {N["end"], place["restore"]}),
        ("a Deck that leaves 200 ms after the change of tab returned", {"tab_late": 200}, set()),
        ("a Deck that leaves 400 ms after the change of tab returned", {"tab_late": 400}, {N["tabout"]}),
        ("a Deck that flaps while the tab is away", {"tab_flap": True}, {N["tabout"]}),
        ("a Deck that comes back 900 ms after the return", {"tab_back_late": 900}, set()),
        ("a Deck that comes back 1.4 s after the return", {"tab_back_late": 1400}, {N["tabback"]}),
        ("an app that takes 1.5 percent of a core, which is printed and not judged", {"cpu": 0.9}, set()),
        ("reads of panes that take 0.5 percent of a core", {"read_cpu": 0.3}, set()),
        ("reads of panes that take 1.5 percent of a core", {"read_cpu": 0.9}, {N["cpu"]}),
        ("a quiet minute of 30 s", {"minute": 30000}, {N["cpu"]}),
        ("reads of panes that grow with no Deck held", {"reads_grow": True}, {N["noread"]}),
        ("a capture that holds a home path", {"capture": {"ok": True, "lines": 40, "home": True, "why": "a home path"}}, {N["capture"]}),
        ("a capture that failed", {"capture": {"ok": False, "lines": 0, "home": False, "why": "no pane with agent rows"}}, {N["capture"]}),
    ]
    bad = 0
    ctx = {"app": APP, "iterm": WIN, "height": H, "grid": GRID}
    for name, knobs, want in cases:
        samples, report, steps = world(**knobs)
        got = j.judge(samples, report, steps, ctx)
        failed = {n for n, ok, _ in got if not ok}
        good = failed == want and [n for n, _, _ in got] == j.NAMES
        bad += not good
        print(f"{'ok  ' if good else 'FAIL'} {name}: fails {len(failed)} checks" + ("" if good else f", wanted {len(want)}"))
        if not good:
            for n in sorted(failed ^ want):
                print(f"       {'unwanted' if n in failed else 'missing '} {n}: {next(w for m, _, w in got if m == n)}")
    samples, report, steps = world()
    nodeck = [{**s, "windows": [w for w in s["windows"] if w["pid"] != APP or w["layer"] == 25]} for s in samples]
    got = j.judge(nodeck, [r for r in report if r["kind"] != "held"], {}, ctx)
    failed = {n for n, ok, _ in got if not ok}
    good = failed == set(j.NAMES) - {N["front"]}  # an empty world holds only that the lane's app was never in front
    bad += not good
    print(f"{'ok  ' if good else 'FAIL'} no Deck, no held line and no step: fails {len(failed)} of {len(j.NAMES)} checks, and none raised")
    # The model, worked by hand: the window at (200,100), 900 by 600; the pane at (200,130), 900 by 570; a cell of 9 by 20 at (205,130).
    # Rows: main line 22, last 25, rule 18, names end at column 34. Right 1100. Last row's bottom 130 + 20 * 26 = 650, main's top 570,
    # the rule's bottom 130 + 20 * 19 = 510. The names end at 205 + 36 * 9 = 529. Three cards have the shapes 108 by 170 and 308 by 62,
    # and the room is 571 wide and 80 tall, so the Deck is the room: [529, 570, 571, 80].
    base = geometry(0, {})
    by_hand = deck_model(base["panes"][0], base["rows"], 3, corners(3)) == [529, 570, 571, 80] and corners(3) == [(108, 170), (308, 62)]
    bad += not by_hand
    print(f"{'ok  ' if by_hand else 'FAIL'} the Deck of three cards on the rows of the base pane is [529, 570, 571, 80]: {deck_model(base['panes'][0], base['rows'], 3, corners(3))}")
    print(f"selftest: {'pass' if not bad else 'fail'}")
    return 0 if not bad else 1
