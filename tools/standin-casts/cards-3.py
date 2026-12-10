# Three cards: the nightly export, looked into by three agents at once. See README.md in this folder.
FILES = {
    "src/exporter.py": "import render\nfrom config import SETTINGS\n\n\ndef run(rows):\n    out = []\n    for row in rows:\n        out.append(render.row(row, SETTINGS))\n    return out\n",
    "src/render.py": "def row(row, settings):\n    return \",\".join(str(row[c]) for c in settings[\"columns\"])\n",
    "src/config.py": "SETTINGS = {\"columns\": [\"id\", \"name\", \"total\"], \"batch\": 1}\n",
}

CAST = {
    "main": "main",
    "files": FILES,
    "agents": {
        "main": agent(
            "The nightly export takes far too long. Find out where the time goes, and tell me what to change.",
            [say("I will look at it from three sides at once: the timings, the code, and the docs. "),
             launch("profile", "Time each step of the export", model="sonnet", effort="medium"),
             launch("reader", "Read the exporter code", model="haiku", effort="low"),
             launch("docs", "Check what the docs say about batching")],
            [say("All three are back. The batch size of 1 is the cause: each row is written on its own, and the render step pays its start-up cost 40 000 times. Set the batch to 500 in src/config.py and the export should take about a tenth of the time.")]),
        "profile": agent(
            "Time the load, render and write steps of the nightly export, one after the other, and report each in seconds.",
            *at(490000,
                [say("I will time the load step first. "), bash("sleep 2", "Time the load step")],
                [say("Now the render step. "), bash("sleep 3", "Time the render step")],
                [bash("sleep 3", "Time the render step")],
                [bash("sleep 3", "Time the render step")],
                [say("Last the write step. "), bash("sleep 2", "Time the write step")],
                [say("The numbers are in.\n\n| Step | Time |\n|---|---|\n| load | 4.2 s |\n| render | 11.8 s |\n| write | 2.1 s |\n\nThe render step takes most of the time.")])),
        "reader": agent(
            "Read src/exporter.py, src/render.py and src/config.py, and say how a row gets from the database to the file.",
            *at(2000,
                [think("Three small files. I should read them together.", 0.2),
                 say("Let me read the three files. "), read("src/exporter.py"), read("src/render.py"), read("src/config.py")],
                [say("Let me read the three files. "), read("src/config.py")],
                [say("Let me read the three files. "), read("src/render.py")],
                [say("The exporter hands each row to render.row, which joins the columns, and the batch setting in config.py is 1.")])),
        "docs": agent(
            "Search the project docs for how the export should batch its rows.",
            *at(790000,
                [mcp("search", query="export batch size")],
                [mcp("search", query="export batch size limits")],
                [mcp("search", query="export memory per batch")],
                [say("The retry policy page says a batch of 500 rows is the tested size.")])),
    },
}
