# Eikana

macOS menu bar app that switches to Eisu / Kana when the left / right Command key is pressed alone (Swift / SwiftPM).
Fork of manabubannai/eikana, distributed under subdiox (bundle ID `com.subdiox.eikana`, Team ID `HY76D57XYN`).

## Critical constraints

- Never post key events synchronously inside the CGEventTap callback: on macOS 26 it deadlocks the whole input system. Post asynchronously (a `Task` on the main actor, run after the callback returns).
- Create the tap at session level (`.cgSessionEventTap`), never `.cghidEventTap`.

## Layout

- `Sources/EiKanaCore`: pure single-press detection (`SinglePressDetector`), no CGEvent. Unit-tested with `swift test`.
- `Sources/EiKana`: event tap (`KeyRemapper`) and menu bar UI (`AppDelegate`).

## Release

- Publishing a GitHub Release tagged `vX.Y.Z` runs `.github/workflows/release.yml`: sets the version from the tag, builds, signs with Developer ID, notarizes, and attaches `Eikana.zip`.
- `Resources/Info.plist` version in the repo is not bumped by CI; the tag is the source of truth.
- Local equivalent: `./build.sh && ./notarize-and-release.sh` (keychain profile `notary`).
