#!/bin/bash
# Starts, through its own script in tools/, each of the seven tools that such a script builds and then starts:
# forecast, capture, replay, hub, panes, views and signin-places. It does not start gen, standin, screens or the release
# lane. A tool that builds may still not start: the linker takes a library from where the build put it, and the loader
# looks only along the tool's own run paths. So this calls each script as a person does, and the script builds in its
# own configuration. The app scheme's Debug build does not say whether a tool starts: Xcode gives a Debug program the
# build folder's own path, and a Release one none.
#
# It starts them all twice, because the tools share one build folder and a build of one can take a library from another.
# Xcode keeps a package's binary framework, Sparkle's here, in that folder only while the scheme that it builds uses
# it, and deletes it at the next build, in the same configuration, of a scheme that does not. So before the second round
# it deletes the program forecast, a Debug tool that does not use Sparkle, so its build is of the configuration of views and
# signin-places, which need it. The script of forecast then builds it through its own scheme. The six others are built by then, so
# each starts on what that build left. When the program is not where this script looks for it, that is a failure, and
# there is no second round. There is none either after a first round that failed, as it would only print each error
# again, under a reason that is not the cause.
#
#   tools/tests/start.sh                 each tool, twice
#   tools/tests/start.sh <tool> ...      these, once: for a change to a tool's own Swift, or to a recording that its start
#                                        reads, which cannot change what a build of another tool takes away
#
# tools/test runs it after the Swift tests, as the change asks. The app scheme's build has then just built forecast, capture,
# views and signin-places, in a session and on a landing alike, so mostly the Release tools are left to build: a script
# rebuilds only when a source is newer than its tool.
#
# It reads the repository's own data, shows nothing on screen and asks macOS for no permission. The tools' answers go
# into a scratch folder of tools/scratch.py, which goes when this script ends, and their builds write .build and the
# project file. It prints a line for each start, and exits 1 when one does not answer, when the program that it deletes
# is not there, or when a tool has no line here. It needs no line that clears the loader's DYLD_ variables: macOS takes
# them away from a script that /bin/bash runs, so a caller's library path reaches no tool.
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 1
scratch="$(/usr/bin/python3 -I tools/scratch.py start)" || exit 1
trap 'rm -rf "$scratch"' EXIT
wanted=" $* " started=" " failed=0 again=""

# start <tool> <its exit status> <words of its answer> [argument ...]
start() {
  local name="$1" status="$2" words="$3" said first got=0
  shift 3
  [[ "$wanted" == "  " || "$wanted" == *" $name "* ]] || return 0
  started="$started$name "
  said="$("tools/$name" "$@" 2>&1 < /dev/null)" || got=$?
  if [[ $got == "$status" && "$said" == *"$words"* ]]; then
    echo "✔ tools/$name starts$again"
  else
    failed=1
    first="$(head -1 <<< "$said" | cut -c1-600)"
    echo "✘ tools/$name does not answer$again: exit $got, not $status with \"$words\". It said first: $first"
    head -4 <<< "$said" | cut -c1-600
  fi
}

start_all() {
  start forecast 0 "After a banked reset." --at after-banked-reset
  start replay 0 '"cards"' cards-3 --json
  # None of these is asked to work: capture reads a store, and the repository holds none, a hub runs until it is stopped, and a
  # read of the panes needs a permission.
  start capture 2 "usage: tools/capture"
  start hub 64 "usage: tools/hub"
  start panes 64 "usage: tools/panes" --no-such-flag
  # Last, because they build the app scheme, and with it the tools above that are Debug builds.
  start views 0 "panel-light.png" panel empty "$scratch/views"
  start signin-places 0 "1 of 1 scenarios" "$scratch/places" panel-opens-the-browser-again
}

start_all
if [[ "$wanted" != "  " ]]; then
  for name in "$@"; do
    [[ "$started" == *" $name "* ]] || { failed=1; echo "✘ tools/tests/start.sh has no line that starts $name."; }
  done
  exit $failed
fi
if [[ $failed == 0 ]]; then
  program=.build/DerivedData/Build/Products/Debug/forecast
  if rm "$program"; then
    again=" again, after a build of forecast alone"
    start_all
  else
    failed=1
    echo "✘ the program of tools/forecast was not where this test expects it, $program, so no tool was started again."
  fi
fi

# A tool, for this script, is a script of tools/ that ends in exec "$tool", the start of the program it built.
for script in $(grep -ls '^exec "$tool"' tools/*); do
  name="${script#tools/}"
  [[ "$started" == *" $name "* ]] || { failed=1; echo "✘ tools/$name is started by no line of tools/tests/start.sh. Add one."; }
done
exit $failed
