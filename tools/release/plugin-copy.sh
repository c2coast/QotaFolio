#!/bin/bash
# Holds the plugin a build of QotaFolio carries, Contents/Resources/Plugin, equal to the repository's tracked plugin/:
# the same files, byte for byte, and nothing else. Claude Code writes .claude-plugin/types/ and tsconfig.json into a
# checkout it loads inline, and git ignores them, so a copy of the folder as it lies would carry them.
#
#   tools/release/plugin-copy.sh <QotaFolio.app>
#
# ship.sh's verify runs it on every export. It reads any built app, a lane's Debug build too.
set -euo pipefail
app="${1:?usage: plugin-copy.sh <QotaFolio.app>}"
root="$(cd "$(dirname "$0")/../.." && pwd)"
copy="$app/Contents/Resources/Plugin"
[ -d "$copy" ] || { echo "plugin-copy: $app carries no plugin at Contents/Resources/Plugin" >&2; exit 1; }
tracked="$(git -C "$root/plugin" ls-files . | LC_ALL=C sort)"
carried="$(cd "$copy" && find . -type f | sed 's|^\./||' | LC_ALL=C sort)"
if [ "$tracked" != "$carried" ]; then
    echo "plugin-copy: the files differ from plugin/'s tracked files:" >&2
    diff <(echo "$tracked") <(echo "$carried") | sed -n 's/^[<>] /  /p' | head -5 >&2
    exit 1
fi
while IFS= read -r file; do
    cmp -s "$root/plugin/$file" "$copy/$file" || { echo "plugin-copy: $file differs from plugin/$file" >&2; exit 1; }
done <<<"$tracked"
echo "plugin-copy: $(wc -l <<<"$tracked" | tr -d ' ') files, equal to plugin/'s tracked files, in $app"
