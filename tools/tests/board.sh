#!/bin/bash
# Runs the board in a built `qota`, as Claude Code will run it, and holds three things:
#   1. each call of board/example/ prints in qota, which runs the board in the engine of macOS, what it prints on Node
#   2. a workflow's script that a stranger wrote gets at nothing, never hangs the command and never fills the memory. The
#      scripts that try are in tools/tests/hostile/
#   3. the process that plays such a script is shut in by macOS: it may open no file and start no program
#
#   tools/tests/board.sh
#
# tools/test runs it after the Swift tests, for a change to what it reads, and it uses the app that they were built with, in a
# session and on a landing alike. Alone it builds the app first when a source is newer.
#
# qota reads nothing here but copies in a scratch folder of tools/scratch.py, which stands for the home folder too, so it meets
# no file of the person and macOS asks him nothing. There is no Node and no git in qota's path. It takes about half a
# minute, because two of the scripts run until the player stops them. It prints a line for each part, and exits 1 when one
# fails.
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 1
scratch="$(/usr/bin/python3 -I tools/scratch.py board)" || exit 1
trap 'rm -rf "$scratch"' EXIT
scratch="$(cd "$scratch" && pwd -P)"
failed=0
app=.build/DerivedData/Build/Products/Debug/QotaFolio.app
say() { if [[ $1 == 0 ]]; then echo "✔ $2"; else failed=1; echo "✘ $2"; fi }

newer() { find board app kit Sources/Qota project.yml \( -name tests -type d \) -prune -o -type f -newer "$app/Contents/MacOS/qota" -print 2> /dev/null | head -1; }
if [[ ! -x "$app/Contents/MacOS/qota" || ! -f "$app/Contents/Resources/board/board.js" || -n "$(newer)" ]]; then
  mkdir -p .build
  xcodegen generate --no-env --quiet --spec project.yml --project . --project-root .
  if ! xcodebuild build -project QotaFolio.xcodeproj -scheme QotaFolio -destination "platform=macOS,arch=$(uname -m)" \
      -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO > .build/board.log 2>&1; then
    grep -E 'error:' .build/board.log
    echo "✘ the app did not build. The whole log is .build/board.log."
    exit 1
  fi
fi

mkdir -p "$scratch/home" "$scratch/out"
cp -R board/example "$scratch/example"
cp -R tools/tests/hostile "$scratch/hostile"
qota="$PWD/$app/Contents/MacOS/qota" cli="$PWD/board/cli.mjs" node="$(command -v node)"
run_qota() { env -i HOME="$scratch/home" CFFIXED_USER_HOME="$scratch/home" PATH=/nowhere "$qota" "$@"; }
run_node() { env -i HOME="$scratch/home" TMP="$scratch/home" PATH="$PATH" "$node" "$cli" "$@"; }

stopped="so the player stopped it."
# A script that is handed in with a work costs its own lines and not the page. It is read under
# the seat of the five calls, and the last of them removes what the board kept.
asker='{"asker": {"seat": "example"}}'
page="$(run_qota board read --root "$scratch/example/work" "$scratch/example/work/plan.md" "$scratch/hostile/spin.js" 2>&1 <<< "$asker")"
[[ $? == 0 && "$page" == *"Opening hours on the branch pages"* && "$page" == *"It was not played to an end. The script"*"$stopped"* ]]
say $? "a script that never ends leaves the page of the work that it came with"

# 1. The five calls, in the order of one estimate.
pushd "$scratch/example" > /dev/null
for who in qota node; do
  for call in read:read draw:draw draw:better workflow:workflow say:say; do
    "run_$who" $([[ $who == qota ]] && echo board) "${call%:*}" < "${call#*:}.json" > "$scratch/out/$who-${call#*:}" 2>&1 || echo "exit $?" >> "$scratch/out/$who-${call#*:}"
  done
done
popd > /dev/null
for page in read draw better workflow say; do
  cmp -s "$scratch/out/qota-$page" "$scratch/out/node-$page" && ! grep -q '^exit ' "$scratch/out/qota-$page"
  say $? "qota prints for board/example/$page.json what Node prints"
  cmp -s "$scratch/out/qota-$page" "$scratch/out/node-$page" || diff "$scratch/out/qota-$page" "$scratch/out/node-$page" | head -6
done

# 2. What each script comes to. One that the player stops ends with 1, and every other is a page that says what happened.
expect() {
  local script="$1" status="$2" words="$3" got=0 said
  said="$(run_qota usage --workflow "$scratch/hostile/$script" 2>&1 < /dev/null)" || got=$?
  [[ $got == "$status" && "$said" == *"$words"* ]]
  say $? "tools/tests/hostile/$script: $(grep -E 'Stops:|stopped|waits|kept it|agents\*\*|does not' <<< "$said" | tail -1 | cut -c1-160)"
}
(expect cpu.js 1 "20 seconds of playing, $stopped"; exit $failed) & slow=$!
(expect regex.js 1 "20 seconds of playing, $stopped"; exit $failed) & slower=$!

# 3. While these two run, macOS is asked of each process whether it may read a file. The command may, and its player may not.
# The player's own path is the app's real one, and on a landing .build/DerivedData is a link.
shut=1 real="$(cd "$app" && pwd -P)"
for _ in $(seq 50); do
  sleep 0.2
  player="$(pgrep -n -f "${real#/private}/Contents/MacOS/qota board player")" || continue
  /usr/bin/python3 -I - "$player" <<< '
import ctypes, sys
check = ctypes.CDLL(None).sandbox_check   # pid, what it would do, and 1 for a path that follows
check.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_int]   # what follows them is handed over as C hands over the rest
may = lambda what, path: check(int(sys.argv[1]), what, 1, path) == 0
sys.exit(0 if check(int(sys.argv[1]), None, 0) == 1 and not may(b"file-read-data", b"/etc/hosts") and not may(b"process-exec", b"/bin/ls") else 1)' && { shut=0; break; }
done
say $shut "the process that plays a script may open no file and start no program"

expect locale.js 0 "**3 agents**"
expect large.js 1 "more than 4 MB"
expect brace.txt 0 "the script does not parse"
expect ctor.js 0 "Function by a constructor: undefined; process: undefined"
expect this.js 0 "holds 0 names, process undefined, module door undefined"
expect deep.js 0 "Maximum call stack size exceeded"
expect never.js 0 "it waits for something that never comes"
expect tamper.js 1 "waits for something that never comes"
expect endless.js 1 "$stopped"
expect memory.js 1 "$stopped"
expect memory2.js 1 "$stopped"
expect spin.js 1 "$stopped"
wait $slow || failed=1
wait $slower || failed=1

# Inside another sandbox, such as the one an agent's shell can have, nothing is played and nothing kept, and the page says both.
page="$(/usr/bin/sandbox-exec -p '(version 1)(allow default)(deny file-write*)' /usr/bin/env -i HOME="$scratch/home" CFFIXED_USER_HOME="$scratch/home" PATH=/nowhere \
  "$qota" board read --root "$scratch/example/work" "$scratch/example/work/plan.md" "$scratch/example/work/check-pages.workflow.js" 2>&1 <<< "$asker")"
[[ $? == 0 && "$page" == *"Opening hours on the branch pages"* && "$page" == *"runs inside a sandbox"* && "$page" == *"could not be kept"* ]]
say $? "inside another sandbox the page comes, and says that the script was not played and the page not kept"

# Standard input that nobody closes is not waited for when a path is the whole call, and one that is closed is an empty call.
from=$SECONDS
run_qota usage --workflow "$scratch/hostile/locale.js" > /dev/null 2>&1 < <(sleep 20)
[[ $? == 0 && $((SECONDS - from)) -lt 10 ]]
say $? "a script named by its path waits for no standard input"
page="$(run_qota board draw 2>&1 <&-)"
[[ $? == 1 && "$page" == "This call holds no drawing." ]]
say $? "a closed standard input is a call with nothing in it"

[[ $failed == 0 ]] && echo "board: pass" || echo "board: fail"
exit $failed
