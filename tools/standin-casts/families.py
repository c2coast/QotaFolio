# Three agents of the main session, each with agents of its own: one parent has 1, one has 3, one has 8, and one of the 3 has an
# agent of its own, so that the tree is three levels deep. Two of the 3 have the same name, and the 8 share most of their words.
PAGES = ["sign-in", "settings", "history", "alerts", "account", "export", "about", "help"]


def page(name, seconds):
    return agent(f"Update the {name} page of the web client to the new component library, and check that it still looks right.",
                 [say(f"Moving the {name} page over. "), wait(seconds, f"Update the {name} page")],
                 [say(f"The {name} page uses the new components and looks the same as before.")])


CAST = {
    "main": "main",
    "files": {},
    "agents": dict(
        {"main": agent(
            "Move the whole product to the new 3.0 stack: the database layer, the API layer and the web client. Each layer has its own agent.",
            [say("Three layers, so three agents. Each of them will split its own work. "),
             launch("db", "Migrate the database layer", model="opus", effort="high"),
             launch("api", "Migrate the API layer", model="opus", effort="high"),
             launch("web", "Migrate the web client", model="sonnet", effort="medium")],
            [say("All three layers are migrated. The rollback script is ready, the report endpoints needed one extra fix, and the eight pages of the web client are on the new components.")]),
         "db": agent(
            "Migrate the database layer to the 3.0 schema. Have one agent write the rollback script while you check the new tables.",
            [say("The tables are a small change, so I will do them myself. The rollback script is a separate job, and I will hand it to an agent. "),
             launch("rollback", "Write the rollback script", model="haiku", effort="low"),
             wait(4, "Check the new tables")],
            [say("The new tables are right, and the rollback script is written and tested.")]),
         "rollback": agent(
            "Write a script that puts the 2.x schema back, and run it once on a copy of the data.",
            [say("Writing the rollback as one transaction, so that it either finishes or changes nothing. "), wait(6, "Run the rollback on a copy")],
            [say("The rollback script restores the old schema in one transaction, and a copy of the data came back unchanged.")]),
         "api": agent(
            "Migrate the API layer to 3.0. Give the account, report and webhook endpoints to three agents.",
            [say("Three groups of endpoints that do not touch each other. "),
             launch("accounts", "Port the account endpoints", model="sonnet", effort="medium"),
             launch("reports-a", "Port the report endpoints", model="sonnet", effort="high"),
             launch("reports-b", "Port the report endpoints", model="haiku", effort="low")],
            [say("All three groups are ported. The report endpoints needed one extra fix for paging.")]),
         "accounts": agent(
            "Port the account endpoints to 3.0: list, rename and remove.",
            [say("Three endpoints, all small. "), wait(7, "Port the account endpoints")],
            [say("The account endpoints are ported and their tests pass.")]),
         "reports-a": agent(
            "Port the first half of the report endpoints to 3.0: the weekly and the monthly report. Have another agent check the paging.",
            [say("The weekly and the monthly report are ported. Paging changed in 3.0, so I will ask for a second look at it. "),
             launch("paging", "Check the report paging", model="haiku", effort="low")],
            [say("The weekly and the monthly report are ported, and the paging now starts at page one.")]),
         "paging": agent(
            "Check that the report endpoints return the right page when you ask for page one, two and the last page.",
            [say("Asking for page one, page two and the last page. "), wait(6, "Check the three pages")],
            [say("Page one and page two are right. The last page returned an empty list, because paging used to start at zero.")]),
         "reports-b": agent(
            "Port the second half of the report endpoints to 3.0: the yearly report and the CSV download.",
            [say("The yearly report first, then the download. "), wait(8, "Port the yearly report")],
            [say("The yearly report and the download are ported.")]),
         "web": agent(
            "Migrate the web client to the new component library. There are eight pages. Give each page to its own agent.",
            [say("Eight pages, and none depends on another, so one agent for each. "),
             *[launch(f"page-{p}", f"Update the {p} page", model=("haiku" if i % 2 else "sonnet"), effort="low") for i, p in enumerate(PAGES)]],
            [say("All eight pages are on the new components.")]),
        },
        **{f"page-{p}": page(p, 5 + (i * 2) % 7) for i, p in enumerate(PAGES)}),
}
