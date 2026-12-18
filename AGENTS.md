# Relay agent instructions

Relay is a native macOS 26+ menu bar utility for moving text and links between devices through QR codes. Keep copy, trigger, scan and dismiss fast and reliable. Preserve existing workflows and user preferences, including shortcuts and update channel, across releases.

## Architecture and interface

- SwiftPM separates testable QR and preferences logic in `Sources/RelayCore` from AppKit lifecycle, presentation, shortcuts and SwiftUI in `Sources/Relay`. Keep UI state on the main actor and move image recognition off it. Use Swift 6 concurrency checking, narrow interfaces and descriptive names.
- Use native SwiftUI and AppKit controls, semantic colours, system accent, SF Symbols and system typography. Use native Liquid Glass APIs and honour light and dark modes, Liquid Glass preferences, Reduce Transparency, Increase Contrast, and Reduce Motion. Custom themes and appearance settings are out of scope.
- Keep the app icon and monochrome menu bar template based on the same Framed Scan glyph. Keep editable sources under `Resources` and the asset renderer in `scripts`. Visually validate both icons after modifying either.
- Prefer Apple frameworks. Keep Sparkle pinned, verify updates to the pin and justify any new dependency.
- Use Core Image and Vision locally. Keep QR modules black on opaque white, with a four-module quiet zone and integer scaling. Preserve the original payload bytes. Ask before opening a decoded website through the explicit Open URL action.
- Read the clipboard only during an invocation or requested action. Never persist or log payloads. Keep analytics, telemetry, tracking, accounts, cloud storage, advertising and remote QR APIs out of the app.

## Development and validation

- Use `main` as the primary branch and separate feature and fix branches, such as `codex/feature/menu-navigation` or `codex/fix/image-import`. Use `release/x.y.z` for release preparation. Open release pull requests into `main` and assign Matthew Allen (`matthewjrallen`). Preserve user changes and avoid direct pushes to a populated `main`.
- Run `scripts/test.sh` and build with `scripts/build-app.sh`. Follow [the manual validation plan](Tests/Manual-Validation.md) for user-facing changes. Report the specific tests run, the runtime and hardware, and remaining checks.
- Use semantic versions, strictly rising decimal build numbers in `Config/Info.plist`, matching changelog entries and annotated `vX.Y.Z` tags at reviewed release PR merge commits. Public releases require explicit authorisation.

## Distribution

- Follow [release setup](docs/RELEASING.md). Keep the bundle identifier, Relay-specific EdDSA identity and permanent feed at `https://matthewjrallen.github.io/relay/appcast.xml`.
- Use Sparkle 2 with signed feeds, pre-extraction verification, and its native channel selection. Stable items are unchannelled. Pre-release subscribes to `prerelease` as well as stable. Keep GitHub’s pre-release flag consistent with the generated feed. Changing channels must never force a downgrade.
- Use the original Relay Keychain identity or its protected CI secret. Guard private keys and prevent exposure in source, terminal output or build logs. Back up the signing key securely and never regenerate it in release automation.
- Package a Universal app and DMG plus a Sparkle-signed ZIP. Relay 1.0.0 uses ad hoc application signing; Developer ID signing, notarisation and stapling are not required. Sparkle EdDSA archive/feed signing and signature verification are mandatory. Disclose that downloads are unnotarised and Gatekeeper may block them in the release notes, signed feed and download site. Keep downloads and checksums on GitHub Releases. Deploy the website and appcast to GitHub Pages and retain prior published entries. Verify public HTTPS downloads, versions, signatures, channel isolation and update relaunch before declaring the workflow verified.
