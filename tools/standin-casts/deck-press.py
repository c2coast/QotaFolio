# qfv room's /deck: a main loop alone, whose turn waits six seconds in Bash, so that a /deck typed meanwhile is typed
# while a turn runs. Later prompts get the final answer again at once. See README.md in this folder.
CAST = {
    "main": "main",
    "files": {},
    "agents": {
        "main": agent(
            "Hold this turn open for a moment, then say that it is over.",
            [say("Holding the turn. "), wait(6, "Hold the turn open")],
            [say("HELD-FINAL the turn is over.")]),
    },
}
