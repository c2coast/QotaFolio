# qfv room's reload: three agents in the background. One ends at once, one about 16 seconds after its launch and one
# about 32. The main loop's turn ends about 10 seconds in, and Claude Code loads the plugin again then, because
# `qfv room` changes the plugin copy's code on disk while the agents work. See README.md in this folder.
CAST = {
    "main": "main",
    "files": {},
    "agents": {
        "main": agent(
            "Start three agents in the background, and let them work while you wait a moment.",
            [say("Three agents, all in the background. "),
             launch("early", "Finish before the reload", bg=True),
             launch("short", "Finish soon after the reload", bg=True),
             launch("long", "Work long after the reload", bg=True)],
            [wait(8, "Wait while the agents work")],
            [say("RELOAD-FINAL the agents work on.")]),
        "early": agent(
            "Run one quick command, then answer.",
            [bash("true", "early's one command")],
            [say("EARLY-FINAL early is done.")]),
        "short": agent(
            "Run four commands of four seconds each, then answer.",
            *[[wait(4, f"short's command {i}")] for i in range(1, 5)],
            [say("SHORT-FINAL short is done.")]),
        "long": agent(
            "Run eight commands of four seconds each, then answer.",
            *[[wait(4, f"long's command {i}")] for i in range(1, 9)],
            [say("LONG-FINAL long is done.")]),
    },
}
