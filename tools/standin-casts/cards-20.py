# Twenty cards, all at work at once: a lead fans out twenty different jobs before a release. They differ in name, in model and effort,
# in how full their context is (3 to 91 %), and in what each one is doing at the moment all twenty are at work. Five are shell calls
# that take 8 to 12 seconds, five are writing an answer that takes about ten, and ten have done a quick tool call (a read, an edit, a write,
# a search) and wait for the model for 8 to 11 seconds.
FILES = {
    "src/keychain.txt": "migrate(old, new):\n  copy each item\n  verify each copy\n  delete the old item\n",
    "src/migrate-notes.txt": "Items are copied in the order they were made.\nThe old item is deleted last.\n",
    "docs/pr-212.diff": "- let wait = 30\n+ let wait = 45\n  // the sign-in timeout\n",
    "docs/icons.txt": "icon-16: ok\nicon-32: ok\nicon-dark-16: blurred\n",
    "src/retry-test.txt": "retries = 3\nsleep = 2\nexpect(attempts) == 3\n",
    "docs/readme-install.txt": "1. Download the app.\n2. Drag it to Applications.\n3. Open it.\n",
    "docs/settings.txt": "store: old\nkeys: theme, alerts, accounts\n",
    "docs/glossary.txt": "Provider: where an account's usage comes from.\nProvider card: one card for each provider.\n",
}

# key, name, model, effort, context in %, what it does, and the seconds it takes
JOBS = [
    ("licences", "Audit licences", "haiku", "low", 3, "shell", "Scan the lockfile for licences"),
    ("alert", "Trace the double alert sound", "sonnet", "medium", 12, "write", None),
    ("settings", "Port settings to the new store", "sonnet", "high", 25, "edit", ("docs/settings.txt", "store: old", "store: new")),
    ("cold", "Profile cold start", "opus", "high", 41, "shell", "Time a cold launch five times"),
    ("notes", "Draft release notes for 2.5", "haiku", "medium", 7, "write", None),
    ("callers", "Find every caller of the old poll loop", "sonnet", "low", 18, "search", "callers of the old poll loop"),
    ("retry", "Fix flaky retry test", "haiku", "low", 49, "edit", ("src/retry-test.txt", "sleep = 2", "sleep = 1")),
    ("appcast", "Check Sparkle feed signatures", "opus", "medium", 55, "shell", "Verify the signature of each feed entry"),
    ("keychain", "Read the keychain migration code", "sonnet", "medium", 64, "read", ("src/keychain.txt", "src/migrate-notes.txt")),
    ("pace", "Write tests for the pace function", "opus", "max", 79, "newfile", ("tests/pace-cases.txt", "case: new account, poll now\ncase: reset in a minute, poll after it\ncase: refused, wait longer\n")),
    ("pins", "Bump dependencies", "haiku", "low", 82, "shell", "Update the package pins"),
    ("curves", "Compare the two forecast curves", "opus", "high", 91, "write", None),
    ("pr", "Review PR 212", "sonnet", "low", 5, "read", ("docs/pr-212.diff",)),
    ("glossary", "Rename Provider to Source in the docs", "haiku", "medium", 33, "edit", ("docs/glossary.txt", "Provider: where", "Source: where")),
    ("crashes", "Summarise last week's crash logs", "sonnet", "high", 22, "search", "crash logs of last week"),
    ("signin", "Reproduce the sign-in timeout on slow networks", "opus", "medium", 15, "shell", "Throttle the network and sign in"),
    ("icons", "Dark mode icon audit", "haiku", "low", 88, "read", ("docs/icons.txt",)),
    ("hub", "Map the hub's error paths", "sonnet", "medium", 46, "search", "hub error replies"),
    ("readme", "Rewrite the README install steps", "sonnet", "low", 9, "write", None),
    ("clean", "Verify clean build on macOS 13", "haiku", "medium", 60, "shell", "Run a clean build"),
]

TEXTS = {
    "alert": "The alert sound is started in two places. The rule that fires it plays it once, and the settings screen plays it again when the rule's row redraws. "
             "That is why it sounds twice only for a rule that is edited and not for one that is added. The row should play nothing at all. "
             "I will leave the rule's call where it is and ask for the row's call to be removed, since the row has no reason to make a sound.",
    "notes": "Version 2.5 adds the weekly summary to the export, a dark mode for the settings screen and the queue length in the status line. "
             "It changes the default batch to 500 and opens sign-in in the browser. It fixes a retry that waited too long and a crash that came "
             "with an empty account list. Nothing in it needs a migration, and the notes can go out with the build as they stand.",
    "curves": "The two curves agree until the third day, and then the older one flattens where the newer one keeps its slope. The older one assumes "
              "that a quiet night stays quiet, and the newer one learns the night from the week before. On the nine days I have, the newer curve "
              "is closer on seven and farther on two, and both of the two are days after a reset. I would keep the newer curve and treat a day "
              "after a reset as a special case, which is a smaller change than it sounds.",
    "readme": "The install steps are three lines and every one of them is right, but they say nothing about the first launch. A new person sees "
              "a menu bar item with no number and does not know that it waits for a sign-in. I would add one step that says to click the item "
              "and choose an account, and one line that says what the item shows before the first reading. The rest can stay as it is.",
}


def job(i, key, name, model, effort, percent, kind, what):
    tokens, ask = percent * 10000, f"{name}. Do that job, and say what you found."
    if kind == "shell":
        seconds = 8 + (i * 5) % 5
        return agent(ask, *at(tokens, [say("I will run it and watch what it prints. "), wait(seconds, what)], [say("It is done, and nothing needs a second look.")]))
    if kind == "write":
        return agent(ask, *at(tokens, [say("Reading what I have before I write it up. "), read("docs/glossary.txt")], [say(TEXTS[key], 1.1)]))
    if kind == "search":
        return agent(ask, *at(tokens, [say("Searching the docs first. "), mcp("search", query=what)], [pause(9 + i % 3), say("The search found what I need, and I have noted it.")]))
    if kind == "read":
        return agent(ask, *at(tokens, [say("Reading the files that matter. "), *[read(p) for p in what]], [pause(8 + i % 4), say("I have read them, and one thing in them needs a change.")]))
    if kind == "edit":
        path, old, new = what
        return agent(ask, *at(tokens, [say("I know the change, so I will make it. "), edit(path, old, new)], [pause(8 + i % 4), say("The change is made.")]))
    path, text = what
    return agent(ask, *at(tokens, [say("The cases are clear, so I will write them down. "), write(path, text)], [pause(9 + i % 3), say("The cases are written.")]))


CAST = {
    "main": "main",
    "files": FILES,
    "agents": dict(
        {"main": agent(
            "Get ready for the 2.5 release: twenty jobs that do not depend on each other, one agent for each. Tell me if any of them finds a problem.",
            [say("Twenty jobs that do not depend on each other, so twenty agents at once. ")]
            + [launch(key, name, model=model, effort=effort) for key, name, model, effort, _, _, _ in JOBS],
            [say("All twenty are back. The release can go out.")])},
        **{key: job(i, key, name, model, effort, percent, kind, what) for i, (key, name, model, effort, percent, kind, what) in enumerate(JOBS)}),
}
