# Releasing Relay

Relay uses SwiftPM, a Universal DMG and a signed Sparkle appcast. The package pins Sparkle 2.10.1. Xcode 26 or newer compiles the layered Icon Composer source and builds both CPU slices. Releases support ad hoc distribution and notarised Developer ID distribution.

## One-time setup

1. In [Relay’s Pages settings](https://github.com/matthewjrallen/relay/settings/pages), use **GitHub Actions** and the custom domain `relay.matthewallen.me`. Cloudflare serves a DNS-only `relay` CNAME in the `matthewallen.me` zone pointing to `matthewjrallen.github.io`. Enable **Enforce HTTPS** after GitHub issues the certificate. Keep `https://matthewjrallen.github.io/relay/appcast.xml` as the permanent feed URL in installed copies. Before publication, run `python3 scripts/appcast.py preflight` to verify that the redirect to the Relay project domain stays on HTTPS.

2. Set up the GitHub Actions `production` environment and limit deployments to `main`. Configure reviewers and protect version tags according to repository policy.
3. For either signing mode, set `RELAY_SPARKLE_PRIVATE_KEY` in the main-only `production` environment. Supply the existing Relay EdDSA key through an encrypted Actions secret.

For notarised Developer ID distribution, also configure these secrets in `production`.

   | Secret | Value |
   | --- | --- |
   | `APPLE_CERTIFICATE_P12` | Base64-encoded Developer ID Application PKCS#12 |
   | `APPLE_CERTIFICATE_PASSWORD` | Password for the PKCS#12 |
   | `APPLE_NOTARY_KEY_P8` | Base64-encoded App Store Connect team API key |

Set environment variables `APPLE_SIGNING_IDENTITY`, `APPLE_NOTARY_KEY_ID` and `APPLE_NOTARY_ISSUER` for Developer ID distribution.

The public key in `Config/Info.plist` belongs to the dedicated `relay` account in Keychain. To verify it after restoring a backup, compare `scripts/sparkle.sh generate_keys -p` with `plutil -extract SUPublicEDKey raw Config/Info.plist`. To back up the key, mount encrypted storage and use `umask 077` with `scripts/sparkle.sh generate_keys -x /path/to/encrypted-volume/relay.private-key`. Keep a second protected copy. Import the same export with `scripts/sparkle.sh generate_keys -f /path/to/encrypted-volume/relay.private-key` on a new signing Mac and repeat the public-key comparison. Keep the export out of the repo, clipboard history, shell logs and build output. Losing this key jeopardises updates for installed copies.

For local Developer ID preparation, select a Developer ID Application identity already installed in Keychain and set `APPLE_SIGNING_IDENTITY`. Store Apple notarisation credentials with `xcrun notarytool store-credentials` and set `APPLE_NOTARY_PROFILE`. Local Sparkle signing commands use Keychain by default. Ad hoc distribution requires the same Sparkle key. Its DMG and app are unnotarised and Gatekeeper can block the downloaded app.

## Prepare and publish

1. Branch from `main` as `release/x.y.z`. Update the short version and increasing build number in `Config/Info.plist` plus the matching changelog section. Run the tests and the manual release checks. From a clean commit, use `scripts/release.sh vX.Y.Z stable ad-hoc` for ad hoc distribution or `scripts/release.sh vX.Y.Z stable developer-id` for notarised distribution. Choose `prerelease` for a later test release. Assets are staged under `dist/x.y.z`.
2. Open a PR into `main` and assign `matthewjrallen`. After review and explicit authorisation, create and push the annotated `vX.Y.Z` tag at the merged release commit. The first release is `v1.0.0`, build `1`, Stable.
3. Dispatch **Release Relay** on `main` with mode **publish**, the tag, its channel and the selected distribution signing mode. The workflow verifies the release PR and tag, builds and tests the app, packages the DMG, and signs the ZIP and appcast with Sparkle. Developer ID mode also notarises the app and DMG. Ad hoc mode adds a Gatekeeper disclosure to the GitHub release notes, signed appcast and website. Only then does the workflow publish the release, deploy Pages and verify public downloads.
4. To promote the newest pre-release after approval, dispatch **promote** with its tag. The workflow verifies existing assets, updates the GitHub pre-release flag and publishes an updated signed feed without rebuilding or overwriting the release assets. The identical build is available to Stable users after promotion. Switching an installed pre-release back to Stable waits for a newer eligible build.
5. Use **deploy** to retry Pages for already published releases without republishing binaries. If a draft remains after a failure, inspect its assets before discarding or completing it. The workflow refuses to overwrite existing assets.

The stable feed URL is [Relay appcast](https://matthewjrallen.github.io/relay/appcast.xml). Stable updates have no channel element. Pre-release entries use `prerelease`. The signed ZIP carries the app, stapled in Developer ID mode. The DMG and checksums are published next to it. Pages serves release links and the signed appcast. Sparkle’s generator signs each archive and produces its metadata. The Pages script retains all published entries and uses Sparkle to sign the aggregate feed with embedded release notes.

The [manual validation plan](../Tests/Manual-Validation.md) covers installation and relaunch from a separate HTTPS staging feed before production is authorised. [Sparkle publishing](https://sparkle-project.org/documentation/publishing/) · [Sparkle customisation](https://sparkle-project.org/documentation/customization/)
