# Building Browsey

How to build Browsey from source, check a change and make a signed app.
What the app does is in the [README](../README.md) and [features.md](features.md);
the rules for working on the code are in [CLAUDE.md](../CLAUDE.md) and [principles.md](principles.md).

## Build from source

You only need this for changes that haven't been released yet, or to work on Browsey itself.
You need an Apple Silicon Mac and Xcode 27, and [Bun](https://bun.sh) to build the test fixtures (`bun tools/fixtures/generate.ts`; the tests that read them are skipped without them).
There is no Xcode project: Browsey is a Swift package with no dependencies beyond the system's frameworks and the system's libarchive.

```bash
scripts/build-app.sh
open "build/Browsey.app"
```

`scripts/build-app.sh debug` builds without optimizations.
Both are signed with your Developer ID Application identity when the keychain has one, as the published app is, so every copy (debug, release, published and notarized) matches one entry in Privacy & Security: what macOS allows one (Full Disk Access, Desktop, Documents and Downloads, Screen Recording) holds for the others and for the next build.
Without that identity a build is signed ad hoc, which changes with every build, so macOS asks again after each rebuild ([tools/capture/README.md](../tools/capture/README.md), "Privacy & Security for every build").

## Checking changes while working on the code

```bash
scripts/ci.sh                      # the app and the tests built with zero warnings, the tests, format lint
scripts/ci.sh --scope <filter>     # the same, with only the tests a swift test filter names
scripts/ci.sh --affected           # the same, with only the test suites the last commit and uncommitted changes reach
scripts/ci.sh --full               # all of it built from clean, and the release app as well
```

Each step prints one line, and the full logs are in `build/logs/`.
What each run checks, and the tests it leaves out unless asked (large files, real windows, release-only), is in [process/code.md](process/code.md), "Testing".
Open issues are in [state/known-issues.md](state/known-issues.md) and [state/battery.md](state/battery.md).

## Making a signed app

To make the app people download, under `build/release`:

```bash
scripts/make-release-app.sh --notarize   # signed and notarized, plus a ZIP and a disk image to share
scripts/make-release-app.sh              # signed with your Developer ID, not notarized
```

Signing uses the Developer ID Application certificate in `~/Documents/Apple Developer Certificates/developerID_application.cer` (or the one `MACOS_SIGN_CERT` names, or the keychain identity `MACOS_SIGN_IDENTITY` names), with its private key in your keychain.
Notarizing uses the `notarytool` keychain profile `browsey` (or the one `MACOS_NOTARY_PROFILE` names);
create it once with `xcrun notarytool store-credentials browsey --apple-id <email> --team-id <team ID>`.
`scripts/make-release-app.sh --help` has the details.

A version comes from git: a release is a commit tagged `vX.Y.Z`, and any other build is named after the last release before it, with how many commits it is past it (`0.1.0+dev.4`).
A release is made with `scripts/release.sh` (its usage says what it does), as [process/releases.md](process/releases.md) says.
Speed is measured on demand: [process/code.md](process/code.md), "Speed".
The README's screenshots come from `scripts/readme-screenshots.sh` ([site/README.md](../site/README.md), "Screenshots").

## How it is built

Browsey is a native Mac app written in Swift with AppKit, with a small C layer where the filesystem work has to be done the way macOS does it.

```text
Sources/Browsey     The app's entry point
Sources/BrowseyAppKit      The windows, views and menus
Sources/BrowseyOperations  Copy, move and paste, the write journal, Undo
Sources/BrowseyFileSystem  Listing, search, folder sizes, app state and other system services
Sources/BrowseyFoundation  The logic that touches neither the disk nor the screen
Sources/CBrowsey    The C helpers
```

