# Five cards: getting the 2.4 release ready. One agent hits the plan's usage limit, one is stopped by hand, one has an agent of its own.
CAST = {
    "main": "main",
    "files": {
        "docs/commits-2.3-2.4.txt": "a41c9e2 Add a weekly summary to the export\n7be03d1 Fix the retry that waited too long\n0c5d7a8 Add dark mode to the settings screen\n91fa2be Change the default batch to 500\nd2e6f40 Fix a crash when the account list is empty\n3b8c1a7 Change the sign-in page to open in the browser\n5ee7d09 Add the queue length to the status line\n68a2f13 Add a menu entry for the health report\n",
        "docs/CHANGELOG-2.3.md": "# 2.3\n\n## Added\n- Export to CSV\n\n## Changed\n- Faster start-up\n\n## Fixed\n- The panel no longer flickers\n",
        "docs/install.md": "# Install\n\nRequires macOS 13 or later.\n\nOpen the disk image and drag the app to Applications.\n",
        "docs/test-run.log": "412 passed in 41.2s\n",
    },
    "agents": {
        "main": agent(
            "Get the 2.4 release ready: the changelog, the tests, the style check, the staging build and the install guide. Tell me what is left.",
            [say("Five jobs, so five agents. The staging build takes a long time, so that one runs in the background. "),
             launch("changelog", "Draft the 2.4 changelog", model="haiku", effort="low"),
             launch("tests", "Run the unit tests", model="sonnet", effort="medium"),
             launch("lint", "Run the style check", model="opus", effort="high"),
             launch("docs", "Update the install guide"),
             launch("watcher", "Watch the staging build", model="haiku", effort="low", bg=True)],
            [say("Four are back. I will stop the staging watch, because it has nothing more to tell me, and run the smoke test. "),
             stop("watcher"), bash("sleep 3", "Run the smoke test", bg=True)],
            [say("The smoke test is running. I will wait for it.")],
            # Claude Code 2.1.341 tells the main loop of the stop it made: a turn of its own.
            [say("The staging watch has stopped. The smoke test is still running.")],
            [say("It passed. One more run, to be sure. "), bash("sleep 3", "Run the smoke test", bg=True)],
            [say("Waiting for the second run.")],
            [say("Both smoke runs passed. Left for you: the style check hit the plan's usage limit and did not run, and I stopped the staging watch before the build finished. The changelog, the tests and the install guide are done.")]),
        "changelog": agent(
            "Draft the changelog for 2.4 from the commits since 2.3 in docs/commits-2.3-2.4.txt, in the same form as docs/CHANGELOG-2.3.md, and save it as docs/CHANGELOG-2.4.md.",
            *at(500000,
                [say("I will read the commit list and last release's notes first. "), read("docs/commits-2.3-2.4.txt"), read("docs/CHANGELOG-2.3.md")],
                [say("The last notes use three headings: Added, Changed and Fixed. I will keep them, and sort the eight commits under them. "),
                 write("docs/CHANGELOG-2.4.md", "# 2.4\n\n## Added\n- A weekly summary in the export\n- Dark mode in the settings screen\n- The queue length in the status line\n- A menu entry for the health report\n\n## Changed\n- The default batch is now 500\n- Sign-in opens in the browser\n\n## Fixed\n- A retry that waited too long\n- A crash when the account list is empty\n")],
                [say("Done. The 2.4 changelog has 4 additions, 2 changes and 2 fixes, under the same three headings as 2.3.")])),
        "tests": agent(
            "Run the unit tests, then run them again, and tell me which test is flaky. Check the log for failures.",
            *at(800000,
                [say("Running the unit tests first. "), bash("sleep 3", "Run the unit tests")],
                [say("One run is not enough to call a test flaky. I will run the suite again. "), bash("sleep 3", "Run the unit tests")],
                [bash("sleep 3", "Run the unit tests")],
                [bash("cat docs/integration.log")],
                [say("All 412 unit tests passed in three runs, so none is flaky. The integration tests were not run, because they need the staging database.")])),
        "lint": agent(
            "Run the style check on the whole tree and list what it finds.",
            *at(120000,
                [say("Starting the style check on the whole tree. "), bash("sleep 2", "Run the style check")],
                [fail("limit")])),
        "docs": agent(
            "Update docs/install.md for 2.4: the new minimum macOS version is 14, and the guide should show the empty-state message in Arabic as well. Ask another agent to translate the message.",
            [say("The guide needs two changes: the minimum macOS version, and the empty-state message in Arabic. I will ask for the translation first. "),
             launch("arabic", "", model="haiku", effort="medium")],
            [say("I have the translation. Now the guide. "), edit("docs/install.md", "macOS 13", "macOS 14"),
             write("docs/empty-state.md", "No data for this week yet.\n\nلا توجد بيانات لهذا الأسبوع بعد.\n")],
            [say("The install guide now asks for macOS 14, and docs/empty-state.md holds the message in English and in Arabic.")]),
        "arabic": agent(
            "Translate the message 'No data for this week yet.' into Arabic, and say it back to me.",
            [say("Here is the translation, written right to left. "), bash("sleep 1", "Check the text direction")],
            [say("لا توجد بيانات لهذا الأسبوع بعد.")]),
        "watcher": agent(
            "Watch the staging build until it finishes, and tell me if it fails.",
            [say("Watching the staging build. "), wait(40, "Wait for the staging build")],
            [say("The staging build finished.")]),
    },
}
