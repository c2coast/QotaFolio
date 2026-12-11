# Three agents that stream for a quiet minute and the first steps, then three more that join on a signal, so six, held until a
# second signal: the session that `qfv deck` runs on an iTerm2 window's own terminal, to prove that the Deck lies on the rows.
# See README.md in this folder.
#
# The signals are files in the session's working folder, which `qfv deck` makes: `go-six` lets the main loop launch the
# other three, and `go-end` lets every agent end. Each wait gives up after 100 s, so a session whose caller is gone ends.
FILES = {"notes.txt": "a\n"}

LINE = "Looking at the export again: the batch is one row, the render step starts for each, and the write waits for both. "


def wait_for(signal, why):
    return bash(f"i=0; while [ ! -e {signal} ] && [ $i -lt 100 ]; do sleep 1; i=$((i+1)); done", why)


def streaming(name, turns, tokens):
    """`turns` turns of about 7 s: a text that streams for 2.5 s, and a Bash call of 4 s."""
    return at(tokens, *[[say(f"{name}, round {i + 1}. " + LINE * 3, 0.4), wait(4, f"{name}, round {i + 1}")] for i in range(turns)])


def worker(name, prompt, turns, tokens):
    return agent(prompt, *streaming(name, turns, tokens), *at(tokens, [wait_for("go-end", f"Wait for the end of {name}")], [say("Fine.")]))


CAST = {"main": "main", "files": FILES, "agents": {
    "main": agent(
        "Watch the export from three sides, and add three more when I say so.",
        [say("Three agents look at the export first. "),
         launch("profile", "Time each step of the export", model="sonnet", effort="medium"),
         launch("reader", "Read the exporter code", model="haiku", effort="low"),
         launch("docs", "Check what the docs say about batching", model="opus", effort="medium")],
        [wait_for("go-six", "Wait for the signal to add three agents")],
        [say("Three more join. "),
         launch("render", "Audit the render step", model="sonnet", effort="high"),
         launch("writer", "Check the write step", model="haiku", effort="low"),
         launch("config", "Review the batch settings", model="opus", effort="medium")],
        [say("Done.")]),
    "profile": worker("Timing", "Time the load, render and write steps of the export, and say each in seconds.", 16, 490000),
    "reader": worker("Reading", "Read the exporter's code, and say how a row reaches the file.", 16, 20000),
    "docs": worker("Docs", "Search the project docs for how the export should batch its rows.", 16, 790000),
    "render": worker("Render", "Audit the render step of the export, and say what it does for each row.", 8, 150000),
    "writer": worker("Writer", "Check the write step of the export, and say when it writes.", 8, 320000),
    "config": worker("Settings", "Review the batch settings of the export, and say which one is too low.", 8, 60000),
}}
