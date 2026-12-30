# Updates

QotaFolio installs each new version by itself, with no question and no window. Sparkle looks every hour, downloads and prepares the new version, and hands the app the install. The app installs at once unless the person is using its panel or windows, or a sign-in waits on him in the browser, and then at the first moment none holds. Sparkle quits the app through its own quit, swaps the bundle, and starts the new version. An open Claude Code session loads the new plugin by itself. `qfv update` shows all of this on a scratch copy of a lane's build, under the real Sparkle. `docs/release/README.md` says which of its two runs a release calls for.

## Sub-features

- `update-install` the copy at the scratch path becomes a new process of the next build, within 120 s of its opening.
- `update-silent` no window of the app or of Sparkle appears, the front app never becomes the app, Sparkle or a system agent that asks the person something, and macOS asks no privacy question for either.
- `update-quit` the old version's socket is gone at its exit, and the new version makes its own.
- `update-plugin` a Claude Code session open through the link posts the new plugin's version within 15 s of the swap, with no restart.
- `update-health` `qota doctor` says the line for updates as automatic, on the old version and on the new.
- `update-gate` with the panel open, the old version stays for 30 s after the download, and the new one runs within 10 s of the panel closing.

## How to get to it (user POV)

- Nothing to press. A new version in the feed is running within the hour. Settings, Updates, "Update QotaFolio automatically" is on by default, and "Check for Updates…" looks at once.
- Settings' Health tab and `qota doctor` have the line "Updates": automatic, off, a copy that cannot replace itself, or looks that have failed for a day.

## Driving it with qfv

Preconditions:

- The owner's word for the run, every time: a second QotaFolio status item appears in his menu bar in each pass, and its panel opens by itself for about half a minute in the second pass, and for a second at each quit. It takes about two minutes. It never activates an app, never types and never moves a window, so he may work in another window.
- The screen is unlocked: `ioreg -n Root -d1 -a | grep -c CGSSessionScreenIsLocked` prints 0. With a locked screen the gate does not run, and the last line says `update: not tried`.
- The menu bar has room for one more status item. A narrow menu bar, such as a remote display's, hides a new item: then the gate is not tried, the last line says `update: not tried` when every other check held, and the quit falls back to SIGTERM. When the installed app's own status item is not in the accessibility tree, `qfv-ax find <its pid> id=qotafolio.statusItem` says so, and the gate would not be tried either.
- The terminal that runs `qfv` has Accessibility: `"$Q" doctor` says so. The gate and the quit press the status item through it.
- No other run of `qfv update` is going. The verb runs on its own lane, `update`, whatever `QFV_LANE` says.

- **First, with nothing on screen.** Run `"$Q" update --dry`. It builds the lane `update` when its build is stale, makes both copies, signs the zip and the feed, serves them, reads them back with Sparkle's `sign_update`, and runs the stand-in session through the link while `tools/hub` stands at the lane's socket and the bundle is swapped by hand. The last line is `update: pass` or `update: fail`.
- **The whole update.** Run `"$Q" update`. It prints a line for each check, `ok` or `FAIL` with what was not so. The last line starts with `update: pass`, `update: fail` or `update: not tried`, which says why the gate could not run. Exit 0 on a pass, 1 on a fail and 3 when the gate was not tried. `qfv` also exits 3 when it refuses to start, and then the last line says `update: fail` and why. `bin/qfv-update --selftest` holds the gate's judge and the verdict on stand-ins, with nothing on screen.
- **What it makes.** Two copies of the lane's bundle in a folder under `/tmp`: N as built, and N+1 one build higher, with the next version and a plugin that says `<v>+update`. In each copy's `Info.plist`, the feed is the run's own server on 127.0.0.1, `SUPublicEDKey` is a throwaway key that `qfv-key` makes, and `LSEnvironment` holds the recording, copied into the scratch folder, and `QOTAFOLIO_UPDATER=sparkle`. That knob gives a lane the real updater, and a lane whose bundle names a feed off this Mac refuses to start. Each copy is signed again by the identity that signed the build. `generate_appcast --ed-key-file` signs N+1's zip and the feed, and reads no Keychain.
- **The first pass.** N is opened with `open -g` from `<scratch>/Applications`. The server holds Sparkle's request for the feed. A stand-in session plays the cast `room-reload` through the link that N's connect errand makes in the session's scratch home. Each copy's mod posts through a witness socket, `tools/standin-record.py`'s proxy, which writes each post down and hands it to the app's own socket. Once N's hub answers a post and `qota doctor` has read N's Health list, the feed is let go.
- **The second pass, the gate.** N is put back, with the lane's preferences cleared, so Sparkle looks at once. The status item is pressed and the panel opens. Then the feed is let go. The panel stays open for 30 s after the download, and then the status item is pressed again.
- **Proof.** The evidence folder is the second line of the output, in `.artifacts/verify/`. It holds `update.txt`, the output; `appcast.xml`; `feed.json`, every request with its time; `witness/posts.jsonl`, every post with its plugin version; `processes.json`, every process of the lane and of Sparkle with when it was first seen; `path.json`, the build at the scratch path and the lane's socket's inode over time; `windows.jsonl`, the window list and the front app ten times a second, with bounds and no titles; `doctor-n.txt` and `doctor-n1.txt`; `session.txt` and `session/`; `n.stdout`; and `unified.log`, what the lane's and Sparkle's processes logged.
- **Cleanup.** The verb quits each copy through its panel's Quit, and sends SIGTERM only when the Quit cannot be reached, and says so. It removes the lane's preferences, support folder, caches and HTTP storage, the scratch folder, the LaunchServices records of the copies and of Sparkle's launcher copies, and the privacy record of any prompt the run caused. Then run `QFV_LANE=update "$Q" clean`.

## Gotchas

- A copy opened through LaunchServices answers for itself to macOS's privacy rules. A lane started from the terminal borrows the terminal's permissions, so the same read asks nothing there. A copy that read its recording from a worktree on the Desktop asked "“QotaFolio” would like to access files in your Desktop folder". So the copies read only from `/tmp`: the recording is copied, N's output goes to the scratch folder, and the build folder's library search path is deleted from the copy's programs. The check of tccd's log catches a new question.
- An ad-hoc signature does not work. Sparkle's `Autoupdate` is signed by the team, and it refuses an XPC peer whose leaf certificate is not the team's: "Received message forbidden due to code signing requirement", and Sparkle says the remote port was invalidated. A hardened ad-hoc copy also cannot load the build's team-signed `QotaFolio.debug.dylib`. Signing with the build's own identity is also the release's path: the same team on both sides, so Sparkle swaps atomically and runs `gktool scan`.
- Sparkle's relaunch drops the environment. Whatever the relaunched N+1 needs is in the copy's `LSEnvironment`, and N is opened through LaunchServices too, so both read it the same way.
- Claude Code decides that a plugin changed by each file's time and size. N+1's `plugin.json` and `register.ts` are written at the run, with a longer version, so they differ in size whatever the clock says.
- The updater keeps a floor, `update.highestObservedBuild`, and Sparkle keeps its last look. Both live in the lane's preferences, which each pass clears. Otherwise the second N would not look for an hour.
- The status item is pressed only after it is in the accessibility tree. A copy that started half a second ago has none yet.
- This Sparkle shows its waiting installer as `Updater.app`, which runs from the lane's cache from the download until the install. `Autoupdate` does not show up in the process list.
