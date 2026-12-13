# Eikana

macOS menu bar app that switches to Eisu / Kana when the left / right Command key is pressed alone (Swift / SwiftPM).
Fork of manabubannai/eikana, distributed under subdiox (bundle ID `com.subdiox.eikana`, Team ID `HY76D57XYN`).

## Critical constraints

- Never post key events synchronously inside the CGEventTap callback: on macOS 26 it deadlocks the whole input system. Post asynchronously (a `Task` on the main actor, run after the callback returns).
- Create the tap at session level (`.cgSessionEventTap`), never `.cghidEventTap`.

## Layout

- `Sources/EiKanaCore`: pure single-press detection (`SinglePressDetector`), no CGEvent. Unit-tested with `swift test` (SwiftPM, `Package.swift`).
- `Sources/EiKana`: event tap (`KeyRemapper`) and menu bar UI (`AppDelegate`).
- The app is built with Xcode: `Eikana.xcodeproj` is generated from `project.yml` by XcodeGen. After changing targets, settings or files, run `xcodegen generate` and commit the project. Versions come from `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION`; `Resources/Info.plist` only references build settings.

## Release

- Publishing a GitHub Release tagged `vX.Y.Z` runs `.github/workflows/release.yml`: `swift test`, then `./release.sh` archives (ad-hoc, with `--options=runtime`), exports with Developer ID, notarizes, staples and attaches `Eikana.zip`. Running the workflow manually does the same and uploads an artifact instead.
- Signing always uses the "Developer ID Application" certificate in the keychain; CI imports it from a .p12. Apple's cloud-managed Developer ID certificate cannot be used when xcodebuild authenticates with an App Store Connect API key (fails with "Cloud signing permission error", even with an Admin key), so don't try `-allowProvisioningUpdates -authenticationKey*` for export.
- CI notarizes with an App Store Connect team API key. Secrets: `DEVELOPER_ID_P12_BASE64`, `DEVELOPER_ID_P12_PASSWORD`, `ASC_API_KEY_BASE64`, `ASC_API_KEY_ID`, `ASC_API_ISSUER_ID`, synced from the local keychain with `~/.local/bin/signing-secrets`.
- Auto-update uses Sparkle 2 (SwiftPM package in `project.yml`). `Scripts/make-appcast.sh <tag>` signs the zip with the EdDSA key and writes a single-item `dist/appcast.xml`; CI attaches it to the release, and the app reads `releases/latest/download/appcast.xml` (`SUFeedURL`). The public key is the `SPARKLE_PUBLIC_ED_KEY` build setting; the private key lives in the login keychain (Sparkle `generate_keys`) and in the `SPARKLE_ED_PRIVATE_KEY` secret. `CFBundleVersion` (the workflow run number) must keep increasing for Sparkle to see an update.
- Locally, `./release.sh` without `ASC_API_*` notarizes with the `notary` notarytool profile.
