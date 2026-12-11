FILES = {"notes.txt": "a\n"}
CAST = {"main": "main", "files": FILES, "agents": {
    "main": agent("Look at the notes.", [say("One agent will look. "), launch("solo", "Check the notes file", model="sonnet", effort="medium")], [say("Done.")]),
    "solo": agent("Check the notes file.", *at(30000, [say("Looking. "), wait(4, "Look once")], [wait(4, "Look twice")], [wait(4, "Look again")], [wait(4, "Look last")], [say("Fine.")])),
}}
