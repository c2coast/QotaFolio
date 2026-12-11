# shellcheck shell=bash
# The steps of the release lane that make a release public: the preflight, the notes, the
# appcast and go.sh. ship.sh sources this file and owns the settings, the paths and the
# helpers these functions use. A person runs `ship.sh <step>`, never this file.

# What the update window and the release page say of this version: one tracked file for each
# version, two or three plain sentences a person reads, and no release without one.
NOTES_SRC="$ROOT/docs/release/notes/$VERSION.md"

# The public feed, whose newest build the preflight reads.
feed_url() { printf '%s' "${FEED_URL:-https://github.com/$REPO_SLUG/releases/latest/download/appcast.xml}"; }

require_notes() {
    local where="docs/release/notes/$VERSION.md"
    [ -f "$NOTES_SRC" ] \
        || fail "version $VERSION has no release notes: write $where, two or three plain sentences that say what this version brings a person, and commit it"
    grep '[^[:space:]]' "$NOTES_SRC" >/dev/null || fail "$where is empty: say what version $VERSION brings a person"
    ! grep '{{' "$NOTES_SRC" >/dev/null || fail "$where holds a {{placeholder}}: the notes are the words a person reads, as written"
}

# --- preflight: refuses at the start what would fail after the archive and the notarization.
preflight() {
    say "checking that $VERSION ($BUILD) can be released"
    require_notes
    if [ "$METHOD" = "developer-id" ]; then
        [ -z "$(git -C "$ROOT" status --porcelain)" ] \
            || fail "the tree has uncommitted changes: a release is built from a commit, and go.sh tags it, so commit them first"
        local url published
        url="$(feed_url)"
        published=$(curl -fsSL --max-time 30 "$url" | sed -n 's/.*<sparkle:version>\([0-9][0-9]*\)<.*/\1/p' | sort -n | tail -1) || true
        [ -n "$published" ] || fail "the public feed at $url did not answer with a build, so the lane cannot tell whether build $BUILD is new"
        [ "$BUILD" -gt "$published" ] \
            || fail "the public feed already offers build $published, and a copy updates only to a higher build: raise CURRENT_PROJECT_VERSION in project.yml above $published"
    fi
    say "ready: the notes are written and $VERSION ($BUILD) is new"
}

# --- verify_updates: the shipped app carries the update settings the product decided on.
verify_updates() {
    local plist="$1/Contents/Info.plist" feed="https://github.com/$REPO_SLUG/releases/latest/download/appcast.xml"
    [ "$(plist_value "$plist" SUFeedURL)" = "$feed" ] || fail "the app's SUFeedURL is not $feed"
    [ "$(plist_value "$plist" SUPublicEDKey)" = "$(plist_value "$ROOT/Sources/Info.plist" SUPublicEDKey)" ] \
        || fail "the app's SUPublicEDKey is not the one in Sources/Info.plist"
    [ "$(plist_value "$plist" SUScheduledCheckInterval)" = 3600 ] || fail "the app does not check for updates every hour"
    [ "$(plist_value "$plist" SUAutomaticallyUpdate)" = true ] || fail "the app does not install updates by itself"
    [ "$(plist_value "$plist" SUEnableAutomaticChecks)" = true ] || fail "the app does not check for updates by itself"
}

# --- notes: writes the update window's notes and the release page's text beside the artifacts.
notes() {
    say "writing the notes"
    require_notes
    cp "$NOTES_SRC" "$OUT/notes.md"
    python3 - "$ROOT/docs/release/RELEASE-PAGE.md" "$NOTES_SRC" "$VERSION" "$(shasum -a 256 "$ZIP" | cut -d' ' -f1)" > "$OUT/release-page.md" <<'PY'
import sys
page, notes, version, sha = sys.argv[1:]
text = open(page).read().replace("{{NOTES}}", open(notes).read().strip())
sys.stdout.write(text.replace("{{VERSION}}", version).replace("{{SHA256}}", sha))
PY
    say "written: notes.md, release-page.md"
}

# --- appcast: signs the update feed with the EdDSA key and proves the signature.
#
# The feed holds one item, this version's zip. The public feed is always "the latest release's
# appcast", and a copy that is many versions behind is offered the newest build directly, so no
# older item is needed. SPARKLE_KEY_FILE, which only a rehearsal sets, signs with a key file
# instead of the Keychain's key.
appcast() {
    say "generating the appcast"
    require_notes
    local cast_dir="$OUT/appcast" sign=(--account "$SPARKLE_ACCOUNT")
    [ -z "$SPARKLE_KEY_FILE" ] || { sign=(--ed-key-file "$SPARKLE_KEY_FILE"); say "rehearsal: signing with the key file $SPARKLE_KEY_FILE"; }
    rm -rf "$cast_dir"; mkdir -p "$cast_dir"
    ln "$ZIP" "$cast_dir/" 2>/dev/null || cp "$ZIP" "$cast_dir/"
    cp "$NOTES_SRC" "$cast_dir/QotaFolio-$VERSION.md"
    sparkle_tool generate_appcast "${sign[@]}" \
        --download-url-prefix "https://github.com/$REPO_SLUG/releases/download/v$VERSION/" \
        --link "https://github.com/$REPO_SLUG" --embed-release-notes \
        -o "$OUT/appcast.xml" "$cast_dir" > "$(log appcast)" 2>&1 \
        || fail "generate_appcast failed; read $OUT/logs/appcast.log"
    verify_appcast_item
    verify_appcast_signature
    say "appcast signed and verified against the published key"
}

# The feed holds one item, this version and this build, with the notes inside it.
verify_appcast_item() {
    local feed="$OUT/appcast.xml"
    [ "$(grep -c '<item>' "$feed")" = 1 ] || fail "the appcast does not hold exactly one item"
    grep "<sparkle:version>$BUILD</sparkle:version>" "$feed" >/dev/null || fail "the appcast's item is not build $BUILD"
    grep "<sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>" "$feed" >/dev/null \
        || fail "the appcast's item is not version $VERSION"
    grep -F "$(head -c 60 "$NOTES_SRC")" "$feed" >/dev/null || fail "the appcast's item does not carry docs/release/notes/$VERSION.md"
}

# The enclosure's EdDSA signature, checked against the public key the app ships with.
verify_appcast_signature() {
    local sig pub
    sig=$(sed -n 's/.*edSignature="\([^"]*\)".*/\1/p' "$OUT/appcast.xml" | head -1)
    pub=$(plist_value "$ROOT/Sources/Info.plist" SUPublicEDKey)
    [ -n "$sig" ] || fail "the appcast carries no EdDSA signature"
    python3 - "$sig" "$pub" "$ZIP" <<'PY' || fail "the appcast signature does not verify against SUPublicEDKey"
import base64, subprocess, sys, tempfile
sig, pub, archive = sys.argv[1:]
spki = bytes.fromhex("302a300506032b6570032100") + base64.b64decode(pub)
with tempfile.NamedTemporaryFile(suffix=".der") as key, tempfile.NamedTemporaryFile() as raw:
    key.write(spki); key.flush()
    raw.write(base64.b64decode(sig)); raw.flush()
    sys.exit(subprocess.run(["openssl", "pkeyutl", "-verify", "-pubin", "-inkey", key.name,
                             "-keyform", "DER", "-rawin", "-in", archive, "-sigfile", raw.name],
                            capture_output=True).returncode)
PY
}

# --- draft: writes the go-day commands and stops, because the word is the owner's.
#
# go.sh makes the tag too, at the commit that was built, so a release that is never published
# leaves no tag behind. It runs from the primary checkout, whose branch is `main`, and it
# refuses unless that commit is on main. Run again after a failure it finishes the same release:
# the tag, the push and an unpublished draft are each found where they were left.
#
# Everything go-day needs is written here rather than added to the file afterwards. A
# generated file that has to be edited by hand loses that edit the next time it is
# generated, and the next time is the next release.
draft() {
    say "writing go.sh (nothing runs today)"
    local built primary
    local asset
    for asset in "$ZIP" "$OUT/appcast.xml" "$OUT/release-page.md"; do
        [ -f "$asset" ] || fail "$(basename "$asset") is missing: run the steps before draft first"
    done
    [ -f "$OUT/commit" ] || fail "no record of the commit that was archived; run archive again"
    built=$(cat "$OUT/commit")
    [ "$(git -C "$ROOT" rev-parse HEAD)" = "$built" ] \
        || fail "HEAD is no longer the commit that was archived ($built); run the lane again from the commit to release"
    primary=$(git -C "$ROOT" worktree list --porcelain | sed -n '1s/^worktree //p')
    cat > "$OUT/go.sh" <<GO
#!/bin/bash
# QotaFolio $VERSION ($BUILD): the commands that publish this release, in order. They tag the
# commit the lane built, push main and the tag, and publish $REPO_SLUG's release as the latest,
# which is the feed every copy reads.
set -euo pipefail
cd "$primary"
COMMIT=$built
TAG=v$VERSION
test "\$(git rev-parse --abbrev-ref HEAD)" = main || { echo "not on main"; exit 1; }
test -z "\$(git status --porcelain)" || { echo "the tree is not clean"; exit 1; }
git merge-base --is-ancestor "\$COMMIT" HEAD || { echo "the commit that was built, \$COMMIT, is not on main"; exit 1; }
if git rev-parse -q --verify "refs/tags/\$TAG" >/dev/null; then
    test "\$(git rev-parse "\$TAG^{commit}")" = "\$COMMIT" || { echo "\$TAG already names another commit"; exit 1; }
else
    git tag -a "\$TAG" -m "QotaFolio $VERSION ($BUILD)" "\$COMMIT"
fi
git push origin main
git push origin "\$TAG"

# Drafted first so every asset is in place before anyone is told the release exists.
if gh release view "\$TAG" --repo $REPO_SLUG >/dev/null 2>&1; then
    test "\$(gh release view "\$TAG" --repo $REPO_SLUG --json isDraft --jq .isDraft)" = true \\
        || { echo "\$TAG is already published"; exit 1; }
    gh release upload "\$TAG" --repo $REPO_SLUG --clobber "$ZIP" "$OUT/appcast.xml" "$OUT/dSYMs.zip"
else
    gh release create "\$TAG" --repo $REPO_SLUG --draft --verify-tag --title "QotaFolio $VERSION" \\
        --notes-file "$OUT/release-page.md" "$ZIP" "$OUT/appcast.xml" "$OUT/dSYMs.zip"
fi
gh release edit "\$TAG" --repo $REPO_SLUG --draft=false --latest
GO
    chmod +x "$OUT/go.sh"
    (cd "$ARCHIVE/dSYMs" && ditto -c -k --sequesterRsrc . "$OUT/dSYMs.zip")
    say "prepared: $OUT/go.sh"
    sed -n '2,99p' "$OUT/go.sh"
}
