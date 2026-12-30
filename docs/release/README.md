# Releasing QotaFolio

A release is two commands, run after the change has landed on `main` and the owner has said to publish it. Publishing changes the public update feed. A copy with automatic updates on installs the release within the hour. A copy on 1.0.0 looks once a day and asks with Sparkle's window.

## Making a release

1. **Name the version.** Raise `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml`, and nowhere else. The build number must be above the one the public feed offers, or no copy updates.
2. **Write its notes.** Write `docs/release/notes/<version>.md`: a short plain paragraph that says what the version brings a person. Sparkle's update window shows it to a person whose copy asks before it installs: anyone on 1.0.0, and anyone who switched automatic updates off. That person is offered only the newest build, so the notes stand alone and say what a person on 1.0.0 gets. The release page shows them too. Write for the person, not for the builder. A version with no notes file cannot be released.
3. **Commit both, and land them on `main`.** A release is built from a commit, and `go.sh` tags that commit.
4. **Run the lane** from a checkout of that commit, with nothing uncommitted:

   ```bash
   tools/release/ship.sh health   # is this Mac ready?
   tools/release/ship.sh ship     # preflight → archive → export → verify → notarize → package → notes → appcast → draft
   ```

   `ship` refuses at its start, before the long steps, when the version has no notes, when the tree has uncommitted changes, or when the public feed already offers this build or a higher one. `archive` refuses uncommitted changes on its own too. `ship` ends by printing `go.sh`, and publishes nothing.
5. **Prove the update.** Before every version that goes to the public feed, run the verify skill's `qfv update --dry`, which shows nothing. When the change touched the updater, the app's quit or its lease, run the whole `qfv update` too, at the owner's word. The recipe of both is `.claude/skills/verify-qotafolio/features/update.md`.
6. **Publish it, on the owner's word:**

   ```bash
   bash .artifacts/release/<version>-<build>/go.sh
   ```

   `go.sh` fetches origin's `main` and refuses unless the commit that was built is on it. It makes the annotated tag `v<version>` at that commit, pushes the tag and nothing else, drafts the GitHub release with the zip, the appcast and the debug symbols, and then publishes it as the latest with this version's release page. If it stops halfway, run it again: it finds the tag and an unpublished draft where they were left, and sets the draft's files and text again. It refuses a tag that names another commit, and a release that is already published.

[`ship.sh`](../../tools/release/ship.sh) names its steps in its own header, one sentence each, and says where the artifacts land. The steps that make a release public are in [`publish.sh`](../../tools/release/publish.sh). Who signs and where it publishes are facts about a Mac, not about the source, so they live in `~/.config/qotafolio/ship.env`; [`ship.env.example`](../../tools/release/ship.env.example) is that file with each setting explained. This page is the why behind those steps.

**Nothing publishes itself.** The last step writes `go.sh` and stops; a person runs it. The lane's own rules, `checks/release.test.mjs` and `checks/release-go.test.mjs`, run it all on a scratch tree: the refusals, the tag and the publishing calls, with no network and nothing real.

A rehearsal runs the mechanics with the local development certificate. `ship.sh ship --method development` checks the notes, archives, exports and verifies, and then stops. It does not notarize, package, sign an appcast or draft a release.

## Cloud-managed signing

The team's Developer ID certificate stays at Apple. No private key sits on this Mac, which is the point — a lost laptop cannot sign anything as QotaFolio. Xcode asks Apple to sign at export time, authenticating as the Apple ID signed into it. An App Store Connect API key cannot cloud-sign a Developer ID identity, so the key in `ship.env` notarizes and nothing else. That is why the lane needs both credentials and uses each for one job.

## Why a zip and not a disk image

A disk image would be prettier, and it cannot be honest here. Gatekeeper checks the outermost container it is given, so an image has to carry a signature of its own — and `codesign` has no cloud path, so this lane cannot make one. A zip needs no signature: Gatekeeper looks through it to the app inside, which carries its own stapled ticket, and answers offline for the exact bytes that were downloaded. The lane proves that on every run by unsealing the archive it just made and re-assessing the app inside it.

A signed disk image would need a traditional Developer ID Application certificate, which only the team's Account Holder can create and which puts a private key on this Mac.

## What notarizing and stapling prove

Notarizing sends the signed app to Apple, which scans it and records that this exact binary passed. It is not review: nobody looks at the app, and an approval says only that Apple found no malware and that the signature is a valid Developer ID one. Stapling then writes Apple's ticket into the app bundle, so the Mac that opens it can check the ruling without asking the network. Without the staple, a first launch offline is refused. With it, the person who downloads the zip sees one dialog — *downloaded from the internet, Apple checked it for malicious software* — and clicks **Open**.

## The appcast

The appcast is the update feed Sparkle reads: an XML file listing each version, its download URL, its length, its signature and its notes. The app ships `SUPublicEDKey` in its `Info.plist`; the matching private EdDSA key lives in the login Keychain of the Mac that releases, and an encrypted copy is kept in the owner's credential store, so a lost Mac does not end updates for every installed copy. Sparkle refuses any download whose signature that public key does not verify, so an update cannot be substituted even by whoever controls the download host.

The app's feed URL is `releases/latest/download/appcast.xml`, which GitHub answers with the appcast of the newest published release. So each appcast holds exactly one item, the new zip with its notes: a copy that is many versions behind is offered the newest build directly, and no older item or delta is needed. The lane checks that the file holds one item, for this version and this build, with this version's notes inside it, and that the signature verifies against the key the app ships with. It also reads the exported app's `Info.plist` and refuses a build whose feed, key or update settings are not the ones decided.

## The signing key's one question

The key's item in the login Keychain has an access list: the programs that may read the key without asking. macOS names each by its code hash, and Sparkle's tools are signed ad hoc, so the hash is of their exact bytes. The list also keeps the folder a program was in when it was added, and never checks it. So one press of **Always Allow** for `generate_appcast` holds for every later release on the same Sparkle, whichever folder the lane finds the tool in. A press of **Allow** signs this once, and the next release asks again.

When the lane runs a `generate_appcast` the list does not trust, macOS asks once, with the words *generate_appcast wants to use your confidential information stored in "Private key for signing Sparkle updates" in your keychain. To allow this, enter the "login" keychain password.* That happens after each Sparkle upgrade, because new bytes have a new hash. `ship.sh health` says beforehand whether the signing step will ask, on its `signing` line, and the preflight says it again before the archive. Each reads the item's attributes and its access list, and never the key. Where the access list does not say, the line says that the lane cannot tell.

The lane runs only a `generate_appcast` whose SHA-256 is the one [`sparkle.sh`](../../tools/release/sparkle.sh) pins: Sparkle's own bytes for the version `project.yml` builds. `checks/release-signing.test.mjs` and the preflight refuse a pin for another version. To upgrade Sparkle, download that version's `Sparkle-for-Swift-Package-Manager.zip` from Sparkle's releases, check its SHA-256 against the checksum in Sparkle's `Package.swift` at that tag, and pin the SHA-256 of `bin/generate_appcast` from it. The lane needs no other program on the list.

Publishing makes the release the latest, with `--latest`, and changes the feed at once. A published release is therefore the one thing in the lane that cannot be taken back quietly. Sparkle offers only a build above the one that runs, so a repeated build number would reach nobody: the preflight refuses it.
