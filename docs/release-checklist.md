# Release checklist

How to build, sign, notarize, and check a Cairn release. The steps are generic. Fill in your own signing identity, notarization credentials, and version. This page does not name keychain profiles, team ids, secret values, or machine paths.

GitHub Actions in this fork run only when someone starts them. Pushing a tag does not publish a release. Start the Release workflow by hand and give it the tag to build. The workflow checks out that tag, builds the disk image, and publishes it. It does not write an update feed.

Do not choose a version number on your own. The maintainer picks it. Beta tags look like `v0.8.0-beta.1` and become GitHub pre-releases. A tag with no hyphen, such as `v0.8.0`, becomes a regular release. The version string is the tag without the leading `v`.

The Mac release does not build the iPhone app. Build and test that app separately, as [Cairn for iPhone](ios-app.md) describes.

## Before the build

- [ ] `CHANGELOG.md` has a section whose heading is the full tag, such as `## v0.8.0-beta.1`, and the section is not empty. `script/release_notes.sh` is run with that tag and refuses to continue otherwise.
- [ ] `swift build` succeeds.
- [ ] `script/test_quiet.sh` passes on a Mac.
- [ ] The change does not turn GitHub Actions back on for pushes or pull requests. Every workflow stays `workflow_dispatch`.

## Build and sign

`script/release.sh` builds a universal app (Apple Silicon and Intel), stages `Cairn.app` with the `cairn` helper inside it, signs with a Developer ID Application identity and the hardened runtime, and wraps the app in a disk image. It does not upload anything.

You need:

- The Developer ID Application identity the script should sign with.
- The version, matching the changelog heading.
- Notarization credentials, unless this is a local dry run. Use either a notarytool keychain profile, or an Apple ID with an app-specific password and a team id. A dry run that skips notarization is not a release: other Macs will block it.

An iCloud provisioning profile is optional. When you pass one, the script embeds it and signs with the iCloud entitlements, so Publish to iCloud works in that build. Without it, the app still signs and runs, and Settings explains why publishing is unavailable.

The script also writes debug symbols next to the app for local crash symbolication. Nothing uploads them.

Auto-update stays off. The Info.plist this script writes has no feed URL. Do not point Cairn at OpenUsage's update feed or public key.

## Notarize

When notarization credentials are present, the script:

1. Zips the signed app, submits it to Apple's notary service, and waits.
2. Staples the ticket to the app.
3. Builds the disk image, signs it, submits it, and staples that ticket too.

Both the app and the disk image need a ticket. An app that is only notarized inside the disk image can fail the check once it is copied out.

## Checks before publishing

On the binaries the release script produced:

- [ ] `script/verify_no_demo.sh` reports that the app and the `cairn` helper contain no development sample data and no development-only import fixture. Build those binaries without the development flag. The CI workflow runs this check when it is started by hand. Repeat it on the release binaries.
- [ ] The app binary contains both Apple Silicon and Intel slices.
- [ ] `codesign` accepts the app and the disk image under a strict check.
- [ ] After notarization, the stapler validates both the app and the disk image.
- [ ] The app's Info.plist has no update feed URL.
- [ ] The app's short version is the tag without the leading `v`, including a beta suffix when the tag has one. The changelog heading keeps the `v`.

## Publish

Start the Release workflow by hand with the tag. It publishes `dist/Cairn-<version>.dmg` as a GitHub release named Cairn plus the version. A tag that contains a hyphen is marked as a pre-release. Confirm the release is not left in draft and that the notes are the changelog section, not an empty body.

There is a separate Test Build workflow, also started by hand. It builds the same kind of signed disk image and uploads it as a workflow artifact. It does not create a GitHub release and does not offer the build to installed copies.

## QA

Install the disk image on a Mac that did not build it.

- [ ] The system opens the app without a Gatekeeper block.
- [ ] The menu bar item appears. With at least one account that has a bounded limit, **Icon Style: Text** shows marks and values, and **Icon Style: Bars** shows stacked bars in the same order as the panel.
- [ ] **Settings → Updates** is visible and inactive. Check for Updates does nothing.
- [ ] **Settings → Advanced** has no Sample Data switch.
- [ ] Add one account, or refresh an existing one, and confirm the card matches that provider's page in [Providers](providers.md).
- [ ] If this build embedded an iCloud profile, turn on **Publish to iCloud** and confirm a phone signed into the same iCloud account can read it. If it did not, Settings explains why publishing is unavailable, and the rest of the app still works.
- [ ] `cairn` prints the usage the app last fetched and does not sign in or refresh on its own.
- [ ] Search the output of `cairn` and the last hour of `log show --predicate 'subsystem == "Cairn"' --last 1h` for `Bearer`, `eyJ`, `gho_`, and `code=`. `eyJ` and `gho_` should not match at all. Every `Bearer` or `code=` match should be followed by `[REDACTED]`, apart from longer names such as `status_code=`. Account names that are email addresses show in `cairn` output by design.

Quit the app and launch it again. Accounts, order, and the menu bar style should still be there. Credentials stay in the app's own Keychain.
