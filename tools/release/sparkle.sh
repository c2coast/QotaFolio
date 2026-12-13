# shellcheck shell=bash
# The update-signing key and the one tool the lane lets read it. ship.sh sources this file and owns the settings,
# the paths and `fail`. A person runs `ship.sh <step>`, never this file.
#
# The private EdDSA key is an item of the login Keychain, and its access list names the programs that may read it
# without asking. macOS trusts an ad hoc program such as Sparkle's tools by its code hash, the cdhash, and not by
# its place: the list keeps the place the program had when it was added, and never checks it. So one "Always
# Allow" for generate_appcast holds wherever the lane finds the tool, until Sparkle itself changes, and the lane
# runs no copy whose bytes are not Sparkle's own.

# Sparkle's generate_appcast, as Sparkle 2.9.4 ships it in Sparkle-for-Swift-Package-Manager.zip, whose own
# SHA-256 is the checksum in Sparkle's Package.swift at that tag. project.yml pins the same version.
SPARKLE_VERSION=2.9.4
GENERATE_APPCAST_SHA256=d70b1872fb6a859695f8abc0a403301d151d1c6c83cf427f4a2716c37a48983d
SPARKLE_LABEL="Private key for signing Sparkle updates"

# The preflight refuses a Sparkle that project.yml builds and this file does not pin, before the archive.
require_sparkle_pin() {
    local built
    built=$(sed -n 's/^ *Sparkle: {.*exactVersion: \([0-9.]*\) }.*/\1/p' "$ROOT/project.yml")
    [ "$built" = "$SPARKLE_VERSION" ] \
        || fail "project.yml builds Sparkle ${built:-of no version}, and tools/release/sparkle.sh pins the generate_appcast of Sparkle $SPARKLE_VERSION. Pin the new version's own bytes: download its Sparkle-for-Swift-Package-Manager.zip, check its SHA-256 against the checksum in Sparkle's Package.swift at that tag, and write the SHA-256 of its bin/generate_appcast and the version into sparkle.sh. The first release on it asks for the signing key once."
}

# The path of a generate_appcast on this Mac with Sparkle's own bytes: the archive's, or any other build's.
generate_appcast_path() {
    local bin found=0
    while IFS= read -r bin; do
        found=1
        [ "$(shasum -a 256 "$bin" | cut -d' ' -f1)" = "$GENERATE_APPCAST_SHA256" ] && { printf '%s\n' "$bin"; return 0; }
    done < <(find "$DERIVED/SourcePackages/artifacts/sparkle" "$HOME/Library/Developer/Xcode/DerivedData" \
        -path "*artifacts/sparkle*" -name generate_appcast -type f 2>/dev/null)
    [ "$found" = 1 ] || fail "Sparkle's generate_appcast is not on disk; run archive once to resolve packages"
    fail "no generate_appcast on this Mac has Sparkle $SPARKLE_VERSION's own bytes, so the lane runs none: the key's access list trusts those bytes alone"
}

# The program's code hash, as the access list names it: the slice of this Mac's architecture.
cdhash() { codesign -dvvv "$1" 2>&1 | sed -n 's/^CDHash=//p'; }

# The public key the item says it holds, read from its comment, which generate_keys writes. No secret is read.
# Input: `security find-generic-password` of the item.
item_public_key() { sed -n 's/.*"icmt"<blob>=.*for this key is:\\012\\012\([A-Za-z0-9+/=]*\)".*/\1/p' | head -1; }

# Whether the program of this code hash reads the item of this account without asking, as securityd decides it:
# an entry that may decrypt names the hash, or names no program at all, and the item's partition list, when it has
# one, holds "cdhash:<hash>". A path is never part of it. Input: `security dump-keychain -a` of the item's keychain,
# whose shape is print_access in Apple's SecurityTool/macOS/keychain_utilities.c. Exits 0 when it reads without
# asking, 1 when macOS asks, and 2 when the dump does not say: no hash, no such item or more than one, an entry the
# tool could not print whole, one entry for both decrypt and the partition list, or a partition list it printed as
# invalid. It prints nothing.
signing_trusted() {
    awk -v hash="$1" -v account="$2" '
        function item_end() {
            if (mine) { items++; unreadable = unreadable || bad || described != entries; verdict = decrypt && (!partitioned || partition) }
            mine = acl = svce = acct = decrypt = partitioned = partition = bad = entries = described = 0; kind = ""
        }
        /^keychain: / { item_end() }
        !acl && index($0, "\"svce\"<blob>=\"https://sparkle-project.org\"") { svce = 1 }
        !acl && index($0, "\"acct\"<blob>=\"" account "\"") { acct = 1 }
        /^access: / { acl = 1; mine = svce && acct; entries = $2 + 0 }
        acl && /^        authorizations / {
            d = $0 ~ / decrypt( |$)/; p = $0 ~ / partition_id( |$)/
            if (d && p) bad = 1
            if (p) partitioned = 1
            kind = d ? "decrypt" : p ? "partition" : ""
        }
        acl && /^        description: / {
            described++
            if (kind == "partition") {
                if (index($0, "invalid partition ID")) bad = 1
                if (index($0 ",", "cdhash:" hash ",")) partition = 1
            }
        }
        kind == "decrypt" && /^        applications: <null>$/ { decrypt = 1 }
        kind == "decrypt" && /^ +requirement: / && index($0, "cdhash H\"" hash "\"") { decrypt = 1 }
        END { item_end(); if (hash == "" || items != 1 || unreadable) exit 2; exit verdict ? 0 : 1 }'
}

# What the signing step meets, for the item as `security find-generic-password` prints it: signing_trusted's 0, 1
# or 2, or 3 when no generate_appcast with Sparkle's own bytes is on this Mac yet. The dump holds every item of the
# keychain, so it goes into the judgment's pipe and nowhere else.
signing_verdict() {
    local tool
    tool=$(generate_appcast_path 2>/dev/null) || return 3
    { security dump-keychain -a "$(sed -n '1s/^keychain: "\(.*\)"$/\1/p' <<<"$1")" 2>/dev/null || true; } \
        | signing_trusted "$(cdhash "$tool")" "$SPARKLE_ACCOUNT"
}

# The words health and the preflight say for a verdict of signing_verdict.
signing_words() {
    case "$1" in
        0) printf '%s' "The signing step will not ask: the key's access list and its partition list both trust Sparkle $SPARKLE_VERSION's generate_appcast.";;
        1) printf '%s' "The signing step will ask once. macOS will say that generate_appcast wants to use your confidential information stored in \"$SPARKLE_LABEL\" in your keychain. Type the login password and press Always Allow, and no later release asks until Sparkle changes.";;
        3) printf '%s' "No generate_appcast with Sparkle $SPARKLE_VERSION's own bytes is on this Mac yet, so the lane cannot tell whether the signing step will ask. If it asks, type the login password and press Always Allow.";;
        *) printf '%s' "The lane could not read the key's access list, so it cannot tell whether the signing step will ask. If it asks, type the login password and press Always Allow.";;
    esac
}
