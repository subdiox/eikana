# Eikana

macOS menu bar app that switches to Eisu / Kana when the left / right Command key is pressed alone (Swift / SwiftPM).
Fork of manabubannai/eikana, distributed under subdiox (bundle ID `com.subdiox.eikana`, Team ID `HY76D57XYN`).

## Critical constraints

- Never post key events synchronously inside the CGEventTap callback: on macOS 26 it deadlocks the whole input system. Post asynchronously (a `Task` on the main actor, run after the callback returns).
- Create the tap at session level (`.cgSessionEventTap`), never `.cghidEventTap`.

## Layout

- `Sources/EiKanaCore`: pure single-press detection (`SinglePressDetector`), no CGEvent. Unit-tested with `swift test` (SwiftPM, `Package.swift`).
- `Sources/EiKana`: event tap (`KeyRemapper`) and menu bar UI (`AppDelegate`).
- The app is built with Xcode: `Eikana.xcodeproj` is generated from `project.yml` by XcodeGen. After changing targets, settings or files, run `xcodegen generate` and commit the project (CI fails if it is stale). Versions come from `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION`; `Resources/Info.plist` only references build settings.

## Release

- Publishing a GitHub Release tagged `vX.Y.Z` runs `.github/workflows/release.yml`: `swift test`, then `./release.sh` archives (ad-hoc, with `--options=runtime`), exports with Developer ID, notarizes, staples and attaches `Eikana.zip`. Running the workflow manually does the same and uploads an artifact instead.
- CI signs with Apple's cloud-managed Developer ID certificate through an App Store Connect team API key with **Admin** access (Developer access cannot use cloud-managed certificates), so no .p12 is stored. Secrets: `ASC_API_KEY_BASE64`, `ASC_API_KEY_ID`, `ASC_API_ISSUER_ID`, synced from the local keychain with `~/.local/bin/signing-secrets`.
- Locally, `./release.sh` without `ASC_API_*` signs with the keychain certificate and notarizes with the `notary` notarytool profile.
