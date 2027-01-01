# Uninstall

Uninstall removes every place QotaFolio puts on a Mac: its preferences, its support folder with the store, its caches, its HTTP storage, version 1.0.0's places, the command link, Claude Code's link to the plugin and Claude Code's empty data folder for it, the app's Accessibility entry, and the app itself, which goes to the Trash. One table in `app/uninstall/UninstallPlaces.swift` lists them, and Uninstall QotaFolio…, in Settings' General tab, runs it. `qfv uninstall` runs the same table on the lane, from a copy of the lane's own app, and then lists every place by the lane's identity to show that nothing is left. No app shows on screen.

## Sub-features

- `uninstall-places` every place of the table is there before the run, and gone after it.
- `uninstall-link` the link `~/.claude/skills/qotafolio`, which the app's Connect makes, goes, and so does Claude Code's data folder for the plugin, `~/.claude/plugins/data/qotafolio-skills-dir`.
- `uninstall-app` the app's bundle goes to the Trash.
- `uninstall-owner` the owner's own `~/.local/bin/qota` stays as it was, because only the release removes the command link.
- `uninstall-access` the Accessibility entry is left, unless the run has the owner's word.

## How to get to it (user POV)

- In Settings, General, press Uninstall QotaFolio…, and confirm with Uninstall. The app removes its places and moves itself to the Trash. It does not quit by itself: press Quit QotaFolio on its end screen.

## Driving it with qfv

Preconditions:

- No instance of the lane runs, and the lane holds no place of its own. `qfv uninstall` refuses when a launch left a store, preferences, caches or HTTP storage. Run `"$Q" clean` first.

- **The whole uninstall.** Run `"$Q" uninstall`. It builds the lane when the build is stale. It takes about fifteen seconds. It prints a line for each check, `ok` or `FAIL` with what was not so, and the listings before and after. The last line starts with `uninstall: pass` or `uninstall: fail`. Exit 0 on a pass.
- **What it makes.** It copies the lane's app into a scratch folder under `/tmp`, so that the Trash takes the copy and never the build. `tools/standin six --app <copy>` runs the copy's connect errand, which makes the link in a scratch home as a press of Connect does, and a stand-in session that loads the plugin through it. Then it makes the lane's own places under `~/Library` as the app makes them: the store in the support folder through `qfv-store`, a caches folder, an HTTP storage folder and its cookies file, and the preferences through `defaults write`. Claude Code's data folder is made by the session when Claude Code makes it, and by hand, empty, when it does not. The output says which. Claude Code 2.1.332, 2.1.341 and 2.1.345 made no such folder for this plugin in a stand-in session.
- **The errand.** The copy's app runs with `QOTAFOLIO_ERRAND=uninstall` and the scratch home as Claude Code's. It prints `QF_GONE <place>` or `QF_LEFT <place>` for each place, `QF_SKIPPED accessibility`, and `QF_TRASHED <path>` with where the bundle went in the Trash.
- **What it holds.** Every place is there before. The errand removes every place of the table and exits 0. After it, the listing finds no place of the table, no preferences domain, and nothing whose name holds the lane's identifier in `Application Support`, `Caches`, `HTTPStorages`, `Preferences`, `Saved Application State`, `WebKit` or `Logs` under `~/Library`. The owner's `~/.local/bin/qota` leads where it led before. The trashed copy is deleted by the path `QF_TRASHED` printed.
- **What it does not read.** It prints these too. The Keychain: the stage's vault is in memory, and the owner's Keychain is never touched. The login item: a lane's is the stage's stand-in. The Accessibility entry: macOS's privacy store needs Full Disk Access to read. Version 1.0.0's container places and the group's: macOS guards `~/Library/Containers` and `~/Library/Group Containers` as other apps' data, and only a sandboxed 1.0.0 made them, so the errand reaches them as the app and this listing does not.
- **The Accessibility entry, at the owner's word.** Run `"$Q" uninstall --access`. Everything above runs, and the errand also resets the lane's entry under Privacy & Security, Accessibility, through `tccutil`. Its `QF_ACCESS <0 or 1> <what tccutil said>` line is printed, and a check holds it to 1. This reaches the owner's privacy settings, so it needs his word each time. It shows nothing on screen. The lane's entry is the only one it changes, and an entry that was never made is no failure of `tccutil`.
- **Proof.** The evidence folder is the second line of the output, in `.artifacts/verify/`. It holds `before.txt` and `after.txt`, the listings; `errand.txt`, all the errand printed and its exit; `session.txt`, `connect.txt` and `plugins.json` from the stand-in; `store.txt`, what the hub that made the store said; and `verdict.txt`, the output.

## Gotchas

- `qfv uninstall` launches no app and shows nothing on screen, so it needs nobody's word. Only `--access` needs the owner's.
- It runs on the lane's identity only. It never touches the installed app's places or the owner's `~/.claude`: the link and the data folder are in the stand-in's scratch home.
- On a lane the errand prints `QF_GONE commandLink ~/.local/bin/qota` and touches nothing there, because only the release removes the command link. The check of the owner's link holds that it leads where it led before.
- A run that stops before the errand removes what it made of the lane's own places, the scratch folder and the stand-in's folder.
