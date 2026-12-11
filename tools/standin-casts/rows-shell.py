FILES = {"notes.txt": "a\n"}
CAST = {"main": "main", "files": FILES, "agents": {
    "main": agent("Look at the notes two ways.", [say("Two agents will look. "), launch("watch", "Watch the export run"), launch("code", "Read the exporter code")], [say("Done.")]),
    "watch": agent("Watch the export run.", *at(30000, [say("Starting. "), wait(30, "Run the export", bg=True)], [say("Started.")])),
    "code": agent("Read the exporter code.", *at(8000, [say("Looking. "), wait(4, "Look once")], [wait(4, "Look twice")], [wait(4, "Look again")], [wait(4, "Look 4")], [wait(4, "Look 5")], [wait(4, "Look 6")], [wait(4, "Look last")], [say("Fine.")])),
}}
