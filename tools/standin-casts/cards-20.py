# Twenty cards, all at work at once: the checks before a release. Each agent is on one check for between 6 and 13 seconds.
CHECKS = [
    ("the account list", "haiku", "low"), ("the alert rules", "haiku", "low"), ("the sign-in for the first provider", "sonnet", "medium"),
    ("the sign-in for the second provider", "sonnet", "medium"), ("the sign-in for the third provider", "sonnet", "medium"),
    ("the forecast", "opus", "high"), ("the graph in dark mode", "haiku", "medium"), ("the graph in light mode", "haiku", "medium"),
    ("the menu bar strip", "haiku", "low"), ("the Room text", "sonnet", "low"), ("the hub socket", "sonnet", "high"),
    ("the store migration", "opus", "max"), ("the export to CSV", "haiku", "low"), ("the settings window", "sonnet", "medium"),
    ("the keyboard shortcuts", "haiku", "low"), ("the about page", "haiku", "low"), ("the update feed", "sonnet", "low"),
    ("the app icon sizes", "haiku", "medium"), ("the privacy text", "opus", "medium"), ("the crash reporter", "sonnet", "high"),
]
CONTEXT = {2: 40000, 5: 250000, 11: 500000, 14: 760000, 19: 880000}  # a few cards with a fuller context


def check(i, what):
    return agent(f"Run the check of {what} by hand, the way a person would, and say whether it passes.",
                 *at(CONTEXT.get(i, 20000 + 7000 * i),
                     [say(f"Starting the check of {what}. "), wait(6 + (i * 3) % 8, f"Check {what}")],
                     [say(f"The check of {what} passes.")]))


CAST = {
    "main": "main",
    "files": {},
    "agents": dict(
        {"main": agent(
            "Run all twenty pre-release checks, one agent for each, and tell me if any of them fails.",
            [say("Twenty checks that do not depend on each other, so twenty agents at once. ")]
            + [launch(f"c{i}", f"Check {what}", model=model, effort=effort) for i, (what, model, effort) in enumerate(CHECKS)],
            [say("All twenty checks pass. The release can go out.")])},
        **{f"c{i}": check(i, what) for i, (what, _, _) in enumerate(CHECKS)}),
}
