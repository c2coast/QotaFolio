FILES = {"notes.txt": "a\n"}
CAST = {"main": "main", "files": FILES, "agents": {
    "main": agent("Look at the notes three ways.", [say("Three agents will look. "), launch("export", "Time each step of the export"), launch("code", "Read the exporter code"), launch("docs", "Check what the docs say about batching")], [say("Done.")]),
    "export": agent("Time each step of the export.", *at(30000, [say("Looking. "), wait(4, "Look once")], [wait(4, "Look twice")], [wait(4, "Look again")], [wait(4, "Look 4")], [wait(4, "Look 5")], [wait(4, "Look 6")], [wait(4, "Look last")], [say("Fine.")])),
    "code": agent("Read the exporter code.", *at(8000, [say("Looking. "), wait(4, "Look once")], [wait(4, "Look twice")], [wait(4, "Look again")], [wait(4, "Look 4")], [wait(4, "Look 5")], [wait(4, "Look 6")], [wait(4, "Look last")], [say("Fine.")])),
    "docs": agent("Check what the docs say about batching.", *at(120000, [say("Looking. "), wait(4, "Look once")], [wait(4, "Look twice")], [wait(4, "Look again")], [wait(4, "Look 4")], [wait(4, "Look 5")], [wait(4, "Look 6")], [wait(4, "Look last")], [say("Fine.")])),
}}
