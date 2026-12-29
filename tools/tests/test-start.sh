#!/bin/bash
# Starts every tool once, through its own script in tools/, and sees it answer. A tool that builds may still not start:
# the linker takes a library from where the build put it, and the loader looks only along the tool's own run paths. So
# this builds each tool as a person's call of it does, in the scheme and the configuration of its script. The app
# scheme's Debug build does not say it: Xcode gives a Debug program the build folder's own path, and a Release one none.
#
#   tools/tests/test-start.sh
#
# make test runs it after the Swift tests, when only the Release tools are left to build. The landing check runs it by
# its name, on a fresh clone, for a change to a path that .ci.toml gives the shell stack, and there every tool is built
# in its own scheme from nothing. It reads the repository's own data, writes into a scratch folder, shows nothing on
# screen and asks macOS for no permission. It prints a line for each tool, and exits 1 when one does not answer.
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 1
# A path that the caller gave the loader would find a library that the tool itself does not.
unset "${!DYLD_@}"
scratch="$(mktemp -d /tmp/qf-start.XXXXXX)" || exit 1
trap 'rm -rf "$scratch"' EXIT
started=" " failed=0

# start <tool> <its exit status> <words of its answer> [argument ...]
start() {
  local name="$1" status="$2" words="$3" said got=0
  shift 3
  started="$started$name "
  said="$("tools/$name" "$@" 2>&1 < /dev/null)" || got=$?
  if [[ $got == "$status" && "$said" == *"$words"* ]]; then
    echo "✔ tools/$name starts"
  else
    failed=1
    echo "✘ tools/$name does not answer: exit $got, not $status with \"$words\". It said:"
    head -4 <<< "$said" | cut -c1-600
  fi
}

start forecast 0 "After a banked reset." --at after-banked-reset
start migrate 0 "289 readings added" --from kit/tests/fixtures --into "$scratch/history.sqlite"
start capture 0 "0 answers" "$scratch/history.sqlite" --replay
start replay 0 '"cards"' cards-3 --json
# Neither is asked to work: a hub runs until it is stopped, and a read of the panes needs a permission.
start hub 64 "usage: tools/hub"
start panes 64 "usage: tools/panes" --no-such-flag
# Last, because it builds the app scheme, and with it the tools above that are Debug builds.
start views 0 "panel-light.png" panel empty "$scratch/views"

# A tool is a script that ends in its program's start.
for script in $(grep -ls '^exec "$tool"' tools/*); do
  name="${script#tools/}"
  [[ "$started" == *" $name "* ]] || { failed=1; echo "✘ tools/$name is started by no line of tools/tests/test-start.sh. Add one."; }
done
exit $failed
