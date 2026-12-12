#!/bin/bash
# Refuses a build of QotaFolio that carries the stage, the player or the photographer, which are a Debug
# build's alone. Each leaves its names in a binary that holds it: a type's name in its metadata, a word in
# a string. Every knob of the Debug build's views starts QOTAFOLIO_UI_, so one prefix finds them all; the
# recording's knob, a lane's errand, the scratch home a Debug build connects Claude Code in, the real updater that
# qfv update asks a lane for, the stage's printed lines and the Deck's report to qfv deck are named one by one.
# checks/no-stage.test.mjs holds that every knob the app's Swift reads is refused here.
#
#   tools/release/no-stage.sh <QotaFolio.app>
#
# ship.sh's verify runs it on every export. It reads any built app, so it proves the same of an unsigned
# Release archive.
set -euo pipefail
app="${1:?usage: no-stage.sh <QotaFolio.app>}"
for binary in "$app/Contents/MacOS/QotaFolio" "$app/Contents/MacOS/qota" \
    "$app/Contents/Frameworks/QotaFolioKit.framework/QotaFolioKit"; do
    [ -f "$binary" ] || { echo "no-stage: $binary is not in the build" >&2; exit 1; }
    found=$(strings -a "$binary" \
        | grep -E 'QOTAFOLIO_RECORDING|QOTAFOLIO_UI_|QOTAFOLIO_ERRAND|QOTAFOLIO_CLAUDE_HOME|QOTAFOLIO_UPDATER|QF_STAGE|QF_PLAYED|StageClock|InMemoryItemStore|SeededSignIn|PrintingAlertCenter|Photographer|DeckReport' \
        | sort -u | head -3 | tr '\n' ' ' || true)
    [ -z "$found" ] || { echo "no-stage: $(basename "$binary") carries the stage, the player or the photographer: $found" >&2; exit 1; }
done
echo "no-stage: no stage, no player, no photographer in $app"
