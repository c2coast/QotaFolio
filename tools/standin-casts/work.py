# What each turn of a session took: recordings/room/work/ and qfv room's room-work. The main loop launches two agents at
# once and waits for both, writes to the first again, and runs a workflow of two. So it makes seven turns: the person's
# prompt, each agent's launch, the first agent's second turn, each of the workflow's agents, and the main loop's turn that
# the workflow's notice opens once the first has ended. See README.md in this folder.
CAST = {
    "main": "main",
    "files": {},
    "agents": {
        "main": agent(
            "Find out why the export is slow.",
            [say("Two agents first. "),
             launch("reader", "Read the exporter", model="haiku", effort="low"),
             launch("timer", "Time the export", model="sonnet")],
            [send_id("reader", "Now read the importer too.")],
            [wait(3, "Wait for the reader")],
            [say("Then a workflow. "), workflow("both-ways", "writer", "checker")],
            [say("WORK-FINAL the parser is slow.")]),
        "reader": agent(
            "Read the exporter and say what it does twice.",
            [bash("true", "Read the exporter")],
            [say("READER-ONE it parses each line twice.")],
            [say("READER-TWO so does the importer.")]),
        "timer": agent(
            "Time the export once.",
            [say("TIMER-FINAL four seconds.")]),
        "writer": agent(
            "Write the report of what was found.",
            [wait(3, "Write the report")],
            [say("WRITER-FINAL the report is written.")]),
        "checker": agent(
            "Check each number that was found.",
            [say("CHECKER-FINAL each number holds.")]),
    },
}
