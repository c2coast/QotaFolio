# qfv room's resume: an agent answers and ends, Claude Code's list forgets it about 35 seconds later, and the main loop
# sends it a message by its id, which resumes it under the same id for six more seconds. See README.md in this folder.
CAST = {
    "main": "main",
    "files": {},
    "agents": {
        "main": agent(
            "Ask one agent a question, and when it has long finished, ask it a second.",
            [say("One agent, in the background. "), launch("resumed", "Answer two questions in turn", bg=True)],
            [wait(42, "Wait until the agent has long finished")],
            [send_id("resumed", "Now the second question, please.")],
            [say("RESUME-FINAL the agent took the second question.")]),
        "resumed": agent(
            "Answer the first question at once, and the second when it comes.",
            [bash("true", "Answer the first question")],
            [say("FIRST-ANSWER the first question is answered.")],
            [wait(6, "Work on the second question")],
            [say("SECOND-ANSWER the second question is answered.")]),
    },
}
