# Ten cards: looking over every screen before a redesign. Two agents have the same name, "Check the build", and one says the same
# sentence in three steps.
SCREENS = [
    # key, what it is called, what it looks at, seconds it takes, model, effort, what it found
    ("account", "Check the account screen", "the account screen: the list, the rename and the remove button", 6, "sonnet", "medium", "The account list scrolls, rename works, and remove asks first."),
    ("alerts", "Check the alert rules", "the alert rules: adding one, turning one off and the sound", 8, "haiku", "low", "All three alert actions work. The sound plays once, not twice."),
    ("build-a", "Check the build", "the build for macOS 13: it must open and show the panel", 7, "sonnet", "low", "The build opens on macOS 13 and shows the panel in under a second."),
    ("build-b", "Check the build", "the build for macOS 14: it must open and show the panel", 9, "sonnet", "low", "The build opens on macOS 14 and shows the panel in under a second."),
    ("signin", "Check the sign-in flow", "the sign-in flow for a new account, from the button to the first reading", 10, "opus", "high", "A new account signs in and shows its first reading after one poll."),
    ("graph", "Check the history graph", "the history graph in light and dark, with a week and with a month", 11, "haiku", "medium", "The graph draws in both looks. The month view is slower, 0.4 s."),
    ("export", "Check the export", "the export to CSV with two accounts and nine days of history", 8, "haiku", "low", "The export has one row for each reading and no blank lines."),
    ("about", "Check the about page", "the about page: the version, the licence line and the link to the notes", 5, "haiku", "low", "The version and the licence line are right. The link opens the notes."),
    ("keys", "Check the keyboard shortcuts", "the keyboard shortcuts in the menu and in the settings window", 9, "sonnet", "high", "Every shortcut in the menu works. Two in the settings window clash."),
]


def screen(key, title, looks, seconds, found):
    return agent(f"Go over {looks}. Report what works and what does not.",
                 [say(f"Starting with {looks.split(':')[0]}. "), wait(seconds, title)],
                 [say(found)])


CAST = {
    "main": "main",
    "files": {},
    "agents": dict(
        {"main": agent(
            "Go over every screen of the app before the redesign starts, and tell me what is not ready to be redrawn.",
            [say("There are ten things to look at, so ten agents. "),
             *[launch(k, title, model=model, effort=effort) for k, title, _, _, model, effort, _ in SCREENS],
             launch("menu", "Check the menu bar strip", model="opus", effort="medium")],
            [say("All ten are back. Nothing blocks the redesign, but two shortcuts in the settings window clash, and the month view of the graph is slow.")]),
         "menu": agent(
            "Go over the menu bar strip: its text, its colours and what it shows when an account is signed out.",
            *at(490000,
                [say("Looking at the menu bar strip again. "), read("docs/strip.txt")],
                [say("Looking at the menu bar strip again. "), wait(3, "Open the strip with no account")],
                [say("Looking at the menu bar strip again. "), wait(3, "Open the strip with two accounts")],
                [say("The strip shows the right text for no account, one account and two. The colours follow the system look.")]))},
        **{k: screen(k, title, looks, seconds, found) for k, title, looks, seconds, _, _, found in SCREENS}),
}
CAST["files"]["docs/strip.txt"] = "No account: Sign in\nOne account: the percent left\nTwo accounts: the lower percent, and a dot\n"
