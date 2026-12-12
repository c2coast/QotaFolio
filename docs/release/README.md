# Releasing QotaFolio

A release is two commands, with the work of a phase behind them: the phase's pull request has landed on `main`, and the owner has said to publish it. Publishing changes the public update feed, so every copy of the app installs the release within the hour.

## Making a release

1. **Name the version.** Raise `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml`, and nowhere else. The build number must be above the one the public feed offers, or no copy updates.
2. **Write its notes.** Write `docs/release/notes/<version>.md`: two or three plain sentences that say what the version brings a person. Sparkle's update window shows them to a person who has automatic updates off, and to a person updating from a version far behind, who is offered the newest build directly and sees only its notes. The release page shows them too. So each version's notes stand alone, and say what a person on an old version gets. Write for the person, not for the builder. A version with no notes file cannot be released.
3. **Commit both, and land them on `main`.** A release is built from a commit, and `go.sh` tags that commit.
4. **Run the lane**, from the checkout that holds that commit:

   ```bash
   tools/release/ship.sh health   # is this Mac ready?
   tools/release/ship.sh ship     # preflight → archive → export → verify → notarize → package → notes → appcast → draft
   ```

   `ship` refuses at its start, before the long steps, when the version has no notes, when the tree has uncommitted changes, or when the public feed already offers this build or a higher one. It ends by printing `go.sh`, and publishes nothing.
5. **Publish it, on the owner's word:**

   ```bash
   bash .artifacts/release/<version>-<build>/go.sh
   ```

   `go.sh` goes to the primary checkout, which must be on `main` and clean, and refuses unless the commit that was built is on `main`. It makes the annotated tag `v<version>` at that commit, pushes `main` and the tag, drafts the GitHub release with the zip, the appcast and the debug symbols, and then publishes it as the latest. If it stops halfway, run it again: it finds the tag, the push and an unpublished draft where they were left. It refuses a tag that names another commit, and a release that is already published.

[`ship.sh`](../../tools/release/ship.sh) names its steps in its own header, one sentence each, and says where the artifacts land. The steps that make a release public are in [`publish.sh`](../../tools/release/publish.sh). Who signs and where it publishes are facts about a Mac, not about the source, so they live in `~/.config/qotafolio/ship.env`; [`ship.env.example`](../../tools/release/ship.env.example) is that file with each setting explained. This page is the why behind those steps.

**Nothing publishes itself.** The last step writes `go.sh` and stops; a person runs it. The lane's own rule, `checks/release.test.mjs`, runs it all on a scratch tree: the refusals, the tag and the publishing calls, with no network and nothing real.

A rehearsal runs the mechanics with the local development certificate: `ship.sh ship --method development` stops after the appcast, and notarizes, packages and drafts nothing. Setting `SPARKLE_KEY_FILE` in `ship.env` to a throwaway key file makes the appcast step sign with it and read no Keychain, so a rehearsal never touches the real signing key. A real release leaves it empty.

## Cloud-managed signing

The team's Developer ID certificate stays at Apple. No private key sits on this Mac, which is the point — a lost laptop cannot sign anything as QotaFolio. Xcode asks Apple to sign at export time, authenticating as the Apple ID signed into it. An App Store Connect API key cannot cloud-sign a Developer ID identity, so the key in `ship.env` notarizes and nothing else. That is why the lane needs both credentials and uses each for one job.

## Why a zip and not a disk image

A disk image would be prettier, and it cannot be honest here. Gatekeeper checks the outermost container it is given, so an image has to carry a signature of its own — and `codesign` has no cloud path, so this lane cannot make one. A zip needs no signature: Gatekeeper looks through it to the app inside, which carries its own stapled ticket, and answers offline for the exact bytes that were downloaded. The lane proves that on every run by unsealing the archive it just made and re-assessing the app inside it.

If the drag-to-Applications window is ever wanted, the `dmg` and `staple` steps build one — but it needs a traditional Developer ID Application certificate, which only the team's Account Holder can create and which puts a private key on this Mac. That is a product decision, not a build step.

## What notarizing and stapling prove

Notarizing sends the signed app to Apple, which scans it and records that this exact binary passed. It is not review: nobody looks at the app, and an approval says only that Apple found no malware and that the signature is a valid Developer ID one. Stapling then writes Apple's ticket into the app bundle, so the Mac that opens it can check the ruling without asking the network. Without the staple, a first launch offline is refused. With it, the person who downloads the zip sees one dialog — *downloaded from the internet, Apple checked it for malicious software* — and clicks **Open**.

## The appcast

The appcast is the update feed Sparkle reads: an XML file listing each version, its download URL, its length, its signature and its notes. The app ships `SUPublicEDKey` in its `Info.plist`; the matching private EdDSA key lives in the login Keychain of the Mac that releases, and it never travels. Sparkle refuses any download whose signature that public key does not verify, so an update cannot be substituted even by whoever controls the download host.

The app's feed URL is `releases/latest/download/appcast.xml`, which GitHub answers with the appcast of the newest published release. So each appcast holds exactly one item, the new zip with its notes: a copy that is many versions behind is offered the newest build directly, and no older item or delta is needed. The lane checks that the file holds one item, for this version and this build, with this version's notes inside it, and that the signature verifies against the key the app ships with. It also reads the exported app's `Info.plist` and refuses a build whose feed, key or update settings are not the ones decided.

Publishing makes the release the latest, with `--latest`, and changes the feed at once. A published release is therefore the one thing in the lane that cannot be taken back quietly. Sparkle offers only a build above the one that runs, so a repeated build number would reach nobody: the preflight refuses it.
