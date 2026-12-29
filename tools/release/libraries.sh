#!/bin/bash
# Refuses a build of QotaFolio that a Mac could not start, because a library one of its programs links is not in the
# bundle. Nothing else says so: Xcode archives an app whose framework it never embedded, and on the Mac that built it
# a Debug build finds that framework in the build folder.
#
#   tools/release/libraries.sh <QotaFolio.app>
#
# It reads every program in the bundle, Sparkle's two with it, and every library each one reaches, once for each
# architecture the program holds, because a Mac starts one of them and loads that one alone: each file is read by that
# architecture's own load commands and run paths, and a library that lacks the architecture is not there. A library
# named by a run path, @rpath, must be a file inside the bundle by a run path of the program or of a library that led to
# it. A run path that leaves the bundle proves nothing, so it does not count. A library named by a path must be macOS's
# own, in /usr/lib or /System, or inside the bundle. It starts nothing.
#
# In one thing it asks more than macOS's loader, which starts a program without a library it links weakly. Such a
# library is refused here too: the app is built with every library it links, so one that is missing was left out.
#
# ship.sh's verify runs it on every export. It reads any built app, so it proves the same of an unsigned
# Release archive.
set -euo pipefail
app="$(cd "${1:?usage: libraries.sh <QotaFolio.app>}" && pwd -P)"
missing=0

# A path as the image in the folder $2 means it, in a program of the folder $program.
expand() {
    case "$1" in
        @executable_path*) printf '%s\n' "$program${1#@executable_path}";;
        @loader_path*) printf '%s\n' "$2${1#@loader_path}";;
        *) printf '%s\n' "$1";;
    esac
}

# Holds every library that the image $1 links for the architecture $arch, and every library those link, with the run
# paths $2 of the images that led to it, one a line. An image is read once for each architecture of a program.
follow() {
    local image="$1" paths="$2" folder loads kind name places place found
    case "$seen" in *"|$image|"*) return;; esac
    seen="$seen|$image|"
    folder="$(dirname "$image")"
    loads="$(otool -arch "$arch" -l "$image" | awk '
        $1 == "cmd" { command = $2 }
        ($1 == "name" && command ~ /_DYLIB$/ && command != "LC_ID_DYLIB") || ($1 == "path" && command == "LC_RPATH") {
            kind = $1; sub(/^ *(name|path) /, ""); sub(/ \(offset [0-9]+\)$/, ""); print kind, $0
        }' | sort -u)"
    # Every image links macOS's libSystem at least, so an image with nothing to read was not read.
    [ -n "$loads" ] || { echo "libraries: $image could not be read" >&2; exit 1; }
    while read -r kind name; do
        [ "$kind" = path ] && paths="$paths"$'\n'"$(expand "$name" "$folder")"
    done <<<"$loads"
    while read -r kind name; do
        [ "$kind" = name ] || continue
        case "$name" in
            /usr/lib/* | /System/*) continue;;
            @rpath/*) places="$(while read -r place; do printf '%s\n' "$place/${name#@rpath/}"; done <<<"$paths")";;
            *) places="$(expand "$name" "$folder")";;
        esac
        found=""
        while read -r place; do
            place="$(realpath "$place" 2>/dev/null)" || continue
            case "$place" in "$app"/*) lipo "$place" -verify_arch "$arch" 2>/dev/null && { found="$place"; break; };; esac
        done <<<"$places"
        if [ -n "$found" ]; then
            follow "$found" "$paths"
        else
            echo "libraries: ${image#"$app"/} links $name, which is not in the app for $arch" >&2
            missing=1
        fi
    done <<<"$loads"
}

programs=()
while IFS= read -r file; do
    case "$(file -b "$file")" in *Mach-O*executable*) programs+=("$file");; esac
done < <(find "$app" -type f -perm +111)
[ "${#programs[@]}" -gt 0 ] || { echo "libraries: $app holds no program" >&2; exit 1; }
read=""
for file in "${programs[@]}"; do
    program="$(dirname "$file")"
    archs="$(lipo -archs "$file")"
    for arch in $archs; do
        seen=""
        follow "$file" ""
    done
    read="$read, ${file#"$app"/} ($archs)"
done
[ "$missing" = 0 ] || exit 1
echo "libraries: every library is macOS's own or in the app, for ${#programs[@]} programs: ${read#, }"
