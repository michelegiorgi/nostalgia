# Updates

Nostalgia updates itself with Sparkle 2, from GitHub releases alone, with no server of its own. `SUFeedURL` in `Nostalgia-Info.plist` is `releases/latest/download/appcast.xml` in the repository, which GitHub sends to the `appcast.xml` attached to the latest release; a draft or a prerelease is never the latest, so neither is offered. The appcast lists that release only. A hand-written updater on the GitHub API was left out: it would have had to do again what Sparkle does, replacing a running app and checking the archive.

Each archive is signed with an EdDSA key. The public key is `SUPublicEDKey`; the private one is in the login keychain of the Mac that publishes, where Sparkle's `generate_keys` put it, and `generate_keys -x` exports it. Without it no update can be signed, and a new key would not be trusted by the copies already installed.

`Scripts/release.sh <version>` publishes from main with a clean tree. The version is the release's `CFBundleShortVersionString`, and the build, `CFBundleVersion`, is the commit count, so it grows with each release; Sparkle compares the build. It builds Release, zips the app with `ditto`, signs the zip with `sign_update`, writes the appcast, tags `v<version>`, and creates the release with both files. It runs on this Mac and not in GitHub Actions, so the private key stays in the keychain and the build uses the Xcode Nostalgia is made with.

`SUEnableAutomaticChecks` is on, so Sparkle checks once a day without first asking. General in Settings has an Updates section with Check for updates automatically and Check for Updates…, and the app menu has Check for Updates… under About Nostalgia. A debug build doesn't start Sparkle, so it never offers a release over the build being worked on, and its Check for Updates… is disabled. Reset Nostalgia… empties Sparkle's defaults with the others, so checks are on again.

The app is signed ad hoc, with no Developer ID. Sparkle trusts the EdDSA signature, so updates install. Gatekeeper still blocks a first copy downloaded from the browser until it is allowed in Privacy & Security, and an ad hoc signature changes with each build, so macOS may ask again for access to protected folders, such as Documents, Desktop, Downloads, or an external disk, when the library's folders are there. A Developer ID with notarization would end both.

The repository is private for now, and GitHub serves a private release's files only to a signed-in user, so the check fails until it is public. A separate public repository for releases was left out, since this one will be public.
