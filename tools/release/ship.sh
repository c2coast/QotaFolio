#!/bin/bash
# QotaFolio release lane. Each step is one sentence; `ship` runs them in order.
#
#   ship.sh health                 Says whether everything the lane needs is present.
#   ship.sh ship                   preflight → archive → export → verify → notarize+staple the app → package → notes → appcast → draft
#   ship.sh preflight              Refuses a release that would fail late: no notes, a dirty tree, a build the feed already has.
#   ship.sh <step>                 Runs one step against the current output directory.
#   ship.sh triage <crash-file>    Reads a crash against the kept dSYMs, or prints the last notary log.
#
# `--method development` rehearses the mechanics with the local development
# certificate; notarize, staple and draft refuse under it. The default is
# developer-id, which signs through the cloud-managed certificate. An App Store
# Connect API key cannot cloud-sign a Developer ID identity, so that export
# authenticates with the Apple ID signed into Xcode and the key notarizes only.
#
# Nothing here creates a repository, pushes a commit, makes a tag or publishes a release:
# `draft` writes go.sh and stops. That file tags, pushes and publishes, and runs on the
# owner's word alone. The steps that make a release public (preflight, notes, appcast and
# draft) are in publish.sh, beside this file.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
METHOD="developer-id"

# Who signs the app and where it publishes are facts about a Mac, not about the source,
# so they live outside the repository. `ship.env.example` beside this script shows the
# shape; every step but health and triage refuses to run until the real file is there.
SETTINGS="${QOTAFOLIO_SHIP_ENV:-$HOME/.config/qotafolio/ship.env}"
KEY_PATH= KEY_ID= ISSUER= TEAM= SPARKLE_ACCOUNT= REPO_SLUG= FEED_URL=
if [ -f "$SETTINGS" ]; then
    # shellcheck source=/dev/null
    . "$SETTINGS"
fi

VERSION=$(awk '/MARKETING_VERSION:/ {gsub(/"/,""); print $2; exit}' "$ROOT/project.yml")
BUILD=$(awk '/CURRENT_PROJECT_VERSION:/ {gsub(/"/,""); print $2; exit}' "$ROOT/project.yml")
OUT="$ROOT/.artifacts/release/$VERSION-$BUILD"
DERIVED="$OUT/DerivedData"
ARCHIVE="$OUT/QotaFolio.xcarchive"
APP="$OUT/export/QotaFolio.app"
DMG="$OUT/QotaFolio-$VERSION.dmg"
ZIP="$OUT/QotaFolio-$VERSION.zip"
# shellcheck source=tools/release/publish.sh
. "$ROOT/tools/release/publish.sh"
AUTH=(-authenticationKeyPath "$KEY_PATH" -authenticationKeyID "$KEY_ID" -authenticationKeyIssuerID "$ISSUER")

# The settings a step cannot proceed without; health reports them instead of refusing.
unset_settings() {
    local name
    for name in KEY_PATH KEY_ID ISSUER TEAM SPARKLE_ACCOUNT REPO_SLUG; do
        [ -n "${!name}" ] || printf '%s ' "$name"
    done
}
require_settings() {
    [ -f "$SETTINGS" ] \
        || fail "this Mac has no release settings: copy tools/release/ship.env.example to $SETTINGS and fill it in"
    local unset_names; unset_names="$(unset_settings)"
    [ -z "$unset_names" ] || fail "$SETTINGS does not set ${unset_names% }"
}

say()  { printf '%s\n' "== $*"; }
fail() { printf '%s\n' "FAIL: $*" >&2; exit 1; }
log()  { mkdir -p "$OUT/logs"; printf '%s\n' "$OUT/logs/$1.log"; }

# --- health: says whether everything the lane needs is present and consistent.
health() {
    local ok=0 warn=0 bad=0
    check() { # status key message
        case "$1" in ok) ok=$((ok+1));; warn) warn=$((warn+1));; fail) bad=$((bad+1));; esac
        printf 'STATUS|%s|%s|%s\n' "$2" "$1" "$3"
    }
    printf 'INFO|version|%s (%s)\n' "$VERSION" "$BUILD"
    local unset_names; unset_names="$(unset_settings)"
    if [ ! -f "$SETTINGS" ]; then
        check fail settings "This Mac has no release settings; copy tools/release/ship.env.example to $SETTINGS."
    elif [ -n "$unset_names" ]; then
        printf 'DETAIL|settings|unset: %s\n' "${unset_names% }"
        check fail settings "The release settings do not name everything the lane needs."
    else
        check ok settings "The release settings for this Mac are in place."
    fi
    if [ "$bad" -ne 0 ]; then
        # Every check below reads those settings, so without them there is one thing wrong,
        # not five.
        printf 'SUMMARY|ok=%d|warn=%d|fail=%d\n' "$ok" "$warn" "$bad"
        return 1
    fi
    [ -f "$KEY_PATH" ] && check ok asc_key "The App Store Connect key is in place." \
        || check fail asc_key "The App Store Connect key file is missing."
    security find-generic-password -l "Private key for signing Sparkle updates" -a "$SPARKLE_ACCOUNT" >/dev/null 2>&1 \
        && check ok sparkle_key "The update-signing key is in the Keychain." \
        || check fail sparkle_key "The update-signing key is not in the Keychain."
    local pub declared
    pub=$(sparkle_tool generate_keys -p --account "$SPARKLE_ACCOUNT" 2>/dev/null || true)
    declared=$(plist_value "$ROOT/Sources/Info.plist" SUPublicEDKey)
    if [ -n "$pub" ] && [ "$pub" = "$declared" ]; then
        check ok key_match "The app's update key matches the signing key."
    else
        printf 'DETAIL|key_match|keychain=%s info_plist=%s\n' "${pub:-unreadable}" "$declared"
        check fail key_match "The app's update key does not match the signing key."
    fi
    security find-identity -p codesigning -v 2>/dev/null | grep "Developer ID Application" >/dev/null \
        && check ok dev_id "A local Developer ID identity exists." \
        || check warn dev_id "No local Developer ID identity; the export signs through the cloud and needs the Apple ID signed into Xcode once."
    command -v xcodegen >/dev/null && check ok xcodegen "The project generator is installed." \
        || check fail xcodegen "xcodegen is missing."
    command -v gh >/dev/null && gh auth status >/dev/null 2>&1 \
        && check ok github "GitHub is signed in for the day the draft goes up." \
        || check warn github "GitHub is not reachable; the draft commands will need it on go-day."
    [ -z "$(git -C "$ROOT" status --porcelain)" ] && check ok git_clean "Every change is committed." \
        || check warn git_clean "Uncommitted changes exist; the release should build from a committed tree."
    printf 'SUMMARY|ok=%d|warn=%d|fail=%d\n' "$ok" "$warn" "$bad"
    [ "$bad" -eq 0 ]
}

# --- archive: archives Release for macOS with the project's own settings, in this Mac's turn (only the xcodebuild holds it).
archive() {
    say "archiving $VERSION ($BUILD)"
    [ "$METHOD" != "developer-id" ] || require_clean_tree
    git -C "$ROOT" rev-parse HEAD > "$OUT/commit"
    (cd "$ROOT" && xcodegen generate --no-env --spec project.yml --project . --project-root . >/dev/null)
    "$ROOT/tools/in-turn" "tools/release/ship.sh archive" \
        xcodebuild -project "$ROOT/QotaFolio.xcodeproj" -scheme QotaFolio -configuration Release \
        -destination 'generic/platform=macOS' -derivedDataPath "$DERIVED" \
        -archivePath "$ARCHIVE" -allowProvisioningUpdates "${AUTH[@]}" archive \
        > "$(log archive)" 2>&1 || { grep -E 'error:' "$OUT/logs/archive.log" >&2 || true; fail "archive did not build; read $OUT/logs/archive.log"; }
    say "archived: $ARCHIVE"
}

# --- export: signs the app for direct distribution and lays it in export/.
export_app() {
    say "exporting with method $METHOD"
    /usr/libexec/PlistBuddy -c "Clear dict" -c "Add method string $METHOD" \
        -c "Add signingStyle string automatic" -c "Add teamID string $TEAM" \
        -c "Add destination string export" "$OUT/ExportOptions.plist" >/dev/null 2>&1 || true
    local extra=()
    # The cloud-managed Developer ID answers to the signed-in Apple ID; handing the API
    # key here makes Xcode use it instead, and the key cannot cloud-sign (FB16835802).
    [ "$METHOD" = development ] && extra=("${AUTH[@]}")
    rm -rf "$OUT/export"
    xcodebuild -exportArchive -archivePath "$ARCHIVE" \
        -exportOptionsPlist "$OUT/ExportOptions.plist" -exportPath "$OUT/export" \
        -allowProvisioningUpdates ${extra[0]+"${extra[@]}"} \
        > "$(log export)" 2>&1 || fail "export did not sign; read $OUT/logs/export.log"
    say "exported: $APP"
}

# --- verify: reads the exported app back and refuses anything a friend should not receive.
verify() {
    say "verifying the exported app"
    local expect="Developer ID Application"
    [ "$METHOD" = development ] && expect="Apple Development"
    codesign --verify --deep --strict "$APP" || fail "the signature does not verify"
    for object in \
        "$APP" \
        "$APP/Contents/Frameworks/Sparkle.framework" \
        "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/Autoupdate" \
        "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/Updater.app" \
        "$APP/Contents/Frameworks/QotaFolioKit.framework" \
        "$APP/Contents/Frameworks/QotaFolioCoreXcode.framework" \
        "$APP/Contents/MacOS/qota"; do
        codesign -dvv "$object" 2>&1 | grep "Authority=$expect" >/dev/null \
            || fail "$(basename "$object") is not signed by $expect"
    done
    local group
    group="$TEAM.group.$(plist_value "$APP/Contents/Info.plist" CFBundleIdentifier)"
    local entitlements
    entitlements="$(codesign -d --entitlements - --xml "$APP" 2>/dev/null)"
    grep -F "$group" <<<"$entitlements" >/dev/null \
        || fail "the App Group entitlement $group did not survive the export"
    grep "get-task-allow" <<<"$entitlements" >/dev/null \
        && fail "a debug entitlement is in the shipped app"
    grep "com.apple.security.app-sandbox" <<<"$entitlements" >/dev/null \
        && fail "the shipped app is sandboxed, and QotaFolio runs outside the sandbox"
    grep "com.apple.security.temporary-exception" <<<"$entitlements" >/dev/null \
        && fail "the shipped app asks for a sandbox exception"
    [ -e "$APP/Contents/embedded.provisionprofile" ] && fail "a provisioning profile is embedded and none belongs"
    [ -e "$APP/Contents/PlugIns" ] && fail "the app carries a PlugIns folder, and it has no extension"
    [ -e "$APP/Contents/Resources/Metadata.appintents" ] && fail "the app carries App Intents metadata, and it has no intent"
    find "$APP/Contents/Frameworks/Sparkle.framework" -name "*.xpc" | grep . >/dev/null \
        && fail "Sparkle carries an XPC service, and the app outside the sandbox needs none"
    local v b
    v=$(plist_value "$APP/Contents/Info.plist" CFBundleShortVersionString)
    b=$(plist_value "$APP/Contents/Info.plist" CFBundleVersion)
    [ "$v ($b)" = "$VERSION ($BUILD)" ] || fail "the app says $v ($b), the project says $VERSION ($BUILD)"
    codesign -dv "$APP" 2>&1 | grep "flags=.*(runtime)" >/dev/null || fail "hardened runtime is off"
    if [ "$METHOD" = "developer-id" ]; then
        codesign -dvv "$APP" 2>&1 | grep "Timestamp=" >/dev/null || fail "no secure timestamp on the app"
        # The app asks macOS about Accessibility only when its code satisfies Asker.releaseRequirement.
        # A release that did not would never read a pane, and would say nothing.
        codesign --verify -R "=$(awk '/releaseRequirement = """/ {f=1; next} f && /"""/ {exit} f {sub(/^ +/, ""); sub(/ \\$/, " "); printf "%s", $0}' \
            "$ROOT/app/outside/iterm2/panes/Asker.swift")" "$APP" 2>/dev/null \
            || fail "the app does not satisfy the release requirement in app/outside/iterm2/panes/Asker.swift, so it would never read iTerm2's panes"
    fi
    "$ROOT/tools/release/no-stage.sh" "$APP" || fail "the shipped app carries what only a Debug build may"
    "$ROOT/tools/release/plugin-copy.sh" "$APP" || fail "the plugin the app carries is not plugin/'s tracked files"
    verify_updates "$APP"
    say "verified: $expect, no sandbox, entitlements intact, versions agree, the plugin as tracked, the update keys as decided"
}

# --- notarize: submits the app to Apple, staples its ticket, and hears Gatekeeper's ruling.
notarize() {
    [ "$METHOD" = "developer-id" ] || fail "a $METHOD build is not notarizable; this step needs the real export"
    say "submitting the app to Apple"
    ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUT/QotaFolio-app.zip"
    xcrun notarytool submit "$OUT/QotaFolio-app.zip" --key "$KEY_PATH" --key-id "$KEY_ID" --issuer "$ISSUER" \
        --wait --output-format json > "$OUT/notarization-app.json" 2> "$(log notarize-app)" \
        || fail "the app submission failed; read $OUT/logs/notarize-app.log"
    local id status
    id=$(python3 -c "import json;print(json.load(open('$OUT/notarization-app.json'))['id'])")
    status=$(python3 -c "import json;print(json.load(open('$OUT/notarization-app.json'))['status'])")
    xcrun notarytool log "$id" --key "$KEY_PATH" --key-id "$KEY_ID" --issuer "$ISSUER" \
        > "$OUT/notarization-app-log.json" 2>/dev/null || true
    [ "$status" = "Accepted" ] || fail "Apple answered $status for the app; read $OUT/notarization-app-log.json"
    rm -f "$OUT/QotaFolio-app.zip"
    xcrun stapler staple "$APP" > "$(log staple-app)" 2>&1 || fail "stapling the app failed"
    xcrun stapler validate "$APP" >/dev/null || fail "the app's stapled ticket does not validate"
    syspolicy_check distribution "$APP" > "$(log syspolicy)" 2>&1 \
        || fail "syspolicy_check refuses the app; read $OUT/logs/syspolicy.log"
    say "app notarized ($id), stapled, and Gatekeeper-clean"
}

# --- package: seals the stapled app in the one container Gatekeeper answers for offline.
#
# A disk image would be prettier, and it cannot be honest here: a cloud-managed team holds
# no local Developer ID key, `codesign` has no cloud path, and an unsigned
# image is refused by Gatekeeper on download — measured, not assumed. The app inside carries
# its own stapled ticket, so a zip needs no signature of its own.
package() {
    say "packaging the stapled app"
    rm -f "$ZIP"
    ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
    local staged="$OUT/zip-check"
    rm -rf "$staged"; mkdir -p "$staged"
    ditto -x -k "$ZIP" "$staged"
    xcrun stapler validate "$staged/QotaFolio.app" >/dev/null \
        || fail "the app in the zip carries no stapled ticket"
    # spctl says nothing on success and speaks only to refuse, so the exit code is the answer.
    spctl --assess --type exec "$staged/QotaFolio.app" > "$(log gatekeeper)" 2>&1 \
        || fail "Gatekeeper refuses the app in the zip; read $OUT/logs/gatekeeper.log"
    spctl --assess --type exec -vv "$staged/QotaFolio.app" > "$(log gatekeeper)" 2>&1 || true
    rm -rf "$staged"
    say "packaged: $ZIP ($(du -h "$ZIP" | cut -f1 | tr -d ' ')), Gatekeeper-accepted from the archive"
}

# --- dmg: lays the stapled app and an Applications shortcut on a compressed disk image.
dmg() {
    say "building the disk image"
    local stage="$OUT/dmg-stage"
    rm -rf "$stage" "$DMG"
    mkdir -p "$stage"
    cp -R "$APP" "$stage/QotaFolio.app"
    ln -s /Applications "$stage/Applications"
    hdiutil create -volname "QotaFolio" -srcfolder "$stage" -ov -format UDZO "$DMG" \
        > "$(log dmg)" 2>&1 || fail "hdiutil did not build the image"
    rm -rf "$stage"
    say "built: $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '))"
}

# --- staple: submits the image to Apple and fixes its ticket, so the download answers offline.
staple() {
    [ "$METHOD" = "developer-id" ] || fail "nothing to staple on a $METHOD build"
    say "submitting the image to Apple"
    xcrun notarytool submit "$DMG" --key "$KEY_PATH" --key-id "$KEY_ID" --issuer "$ISSUER" \
        --wait --output-format json > "$OUT/notarization.json" 2> "$(log notarize)" \
        || fail "the image submission failed; read $OUT/logs/notarize.log"
    local id status
    id=$(python3 -c "import json;print(json.load(open('$OUT/notarization.json'))['id'])")
    status=$(python3 -c "import json;print(json.load(open('$OUT/notarization.json'))['status'])")
    xcrun notarytool log "$id" --key "$KEY_PATH" --key-id "$KEY_ID" --issuer "$ISSUER" \
        > "$OUT/notarization-log.json" 2>/dev/null || true
    [ "$status" = "Accepted" ] || fail "Apple answered $status for the image; read $OUT/notarization-log.json"
    xcrun stapler staple "$DMG" > "$(log staple)" 2>&1 || fail "stapling the image failed; read $OUT/logs/staple.log"
    xcrun stapler validate "$DMG" >/dev/null || fail "the image's stapled ticket does not validate"
    say "image notarized ($id), stapled, and validated"
}

# --- triage: reads a crash with the kept dSYMs, or shows the last notary log.
triage() {
    if [ $# -ge 1 ] && [ -f "$1" ]; then
        exec axsym crash --format=summary --dsym-paths "$ARCHIVE/dSYMs" "$1"
    fi
    [ -f "$OUT/notarization-log.json" ] && exec cat "$OUT/notarization-log.json"
    [ -f "$OUT/notarization-app-log.json" ] && exec cat "$OUT/notarization-app-log.json"
    fail "give me a crash file, or run notarize first for a log to read"
}

# --- helpers
plist_value() { /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null; }
sparkle_tool() {
    local tool="$1"; shift
    local bin
    bin=$(find "$DERIVED/SourcePackages/artifacts/sparkle" -name "$tool" -type f 2>/dev/null | head -1)
    [ -n "$bin" ] || bin=$(find "$HOME/Library/Developer/Xcode/DerivedData" -path "*artifacts/sparkle*" -name "$tool" -type f 2>/dev/null | head -1)
    [ -n "$bin" ] || fail "Sparkle's $tool is not on disk; run archive once to resolve packages"
    "$bin" "$@"
}

ship() {
    preflight; archive; export_app; verify
    if [ "$METHOD" = "developer-id" ]; then
        notarize; package; notes; appcast; draft
    else
        # The appcast signs a zip, which only the notarized app is packaged into, and signs with the release's own key.
        say "rehearsal: notarization, packaging, the notes, the appcast and the draft wait for the developer-id export"
    fi
}

main() {
    local cmd="${1:-health}"; shift || true
    while [ $# -gt 0 ]; do
        case "$1" in
            --method) METHOD="$2"; shift 2;;
            *) break;;
        esac
    done
    mkdir -p "$OUT"
    case "$cmd" in
        health) health;;
        triage) triage "$@";;
        export) require_settings; export_app "$@";;
        archive|verify|package|dmg|notarize|staple|appcast|notes|draft|preflight|ship)
            require_settings; "$cmd" "$@";;
        *) fail "unknown step: $cmd (health preflight archive export verify notarize package notes appcast draft ship triage; dmg and staple build an optional disk image)";;
    esac
}
# Sourced, the file only defines its steps, so a test can call one.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
