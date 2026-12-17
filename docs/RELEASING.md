# Releasing Relay

Relay uses the same SwiftPM and scripts approach as Lookout, with Developer ID distribution and a signed Sparkle appcast as in Distil. The package pins Sparkle 2.10.1. Xcode 26 or newer compiles the layered Icon Composer source and builds both CPU slices. Local builds signed ad hoc are for development.

## One-time setup

1. In the public [Relay repository](https://github.com/matthewjrallen/relay), use `main` as the default branch and select **GitHub Actions** in **Settings → Pages → Build and deployment**.
   Before the first publication, run `python3 scripts/appcast.py preflight`. An account-level Pages custom domain can redirect the project URL. Beyond any legitimate HTTPS redirects, the production route must preserve HTTPS all the way to the appcast. For Relay, the inherited `matthewallen.me` redirect currently needs HTTPS enforcement at the account Pages site. GitHub did not yet expose a certificate for enabling it at the Relay project level.

2. Set up the GitHub Actions `production` environment and limit deployments to `main`. Configure reviewers and protect version tags according to repository policy.
3. For CI, set the following secrets in `production`.

   | Secret | Value |
   | --- | --- |
   | `RELAY_SPARKLE_PRIVATE_KEY` | Original Relay EdDSA export, pasted directly from protected storage |
   | `APPLE_CERTIFICATE_P12` | Base64-encoded Developer ID Application PKCS#12 |
   | `APPLE_CERTIFICATE_PASSWORD` | Password for the PKCS#12 |
   | `APPLE_NOTARY_KEY_P8` | Base64-encoded App Store Connect team API key |

   Set environment variables `APPLE_SIGNING_IDENTITY`, `APPLE_NOTARY_KEY_ID` and `APPLE_NOTARY_ISSUER`.

The public key in `Config/Info.plist` belongs to the dedicated `relay` account in Keychain. To verify it after restoring a backup, compare `scripts/sparkle.sh generate_keys -p` with `plutil -extract SUPublicEDKey raw Config/Info.plist`. To back up the key, mount encrypted storage and use `umask 077` with `scripts/sparkle.sh generate_keys -x /path/to/encrypted-volume/relay.private-key`. Keep a second protected copy. Import the same export with `scripts/sparkle.sh generate_keys -f /path/to/encrypted-volume/relay.private-key` on a new signing Mac and repeat the public-key comparison. Keep the export out of the repo, clipboard history, shell logs and build output. Losing this key jeopardises updates for installed copies.

For local production preparation, select a Developer ID Application identity already installed in Keychain and set `APPLE_SIGNING_IDENTITY`. Store Apple notarisation credentials with `xcrun notarytool store-credentials` and set `APPLE_NOTARY_PROFILE`. The local Sparkle signing commands use Keychain by default.

## Prepare and publish

1. Branch from `main` as `release/x.y.z`. Update the short version and increasing build number in `Config/Info.plist` plus the matching changelog section. Run the tests and the manual release checks. To prepare production assets locally from a clean commit, run `scripts/release.sh vX.Y.Z stable` or use `prerelease` for a later test release. Assets are staged under `dist/x.y.z`.
2. Open a PR into `main` and assign `matthewjrallen`. After review and explicit authorisation, create and push the annotated `vX.Y.Z` tag at the merged release commit. The first release is `v1.0.0`, build `1`, Stable.
3. Dispatch **Release Relay** on `main` with mode **publish**, the tag and its channel. The workflow verifies the release PR and tag, tests, signs and notarises, builds the DMG, signs the ZIP with Sparkle, and publishes from a draft after validating its assets and historical feed. It then deploys Pages and checks public URLs, signatures and metadata.
4. To promote the newest pre-release after approval, dispatch **promote** with its tag. The workflow verifies existing assets, updates the GitHub pre-release flag and publishes an updated signed feed without rebuilding or overwriting the release assets. The identical build is available to Stable users after promotion. Switching an installed pre-release back to Stable waits for a newer eligible build.
5. Use **deploy** to retry Pages for already published releases without republishing binaries. If a draft remains after a failure, inspect its assets before discarding or completing it. The workflow refuses to overwrite existing assets.

The stable feed URL is [Relay appcast](https://matthewjrallen.github.io/relay/appcast.xml). Stable updates have no channel element. Pre-release entries use `prerelease`. The signed ZIP carries the stapled application. The notarised DMG and checksums are published next to it. Pages serves release links and the signed appcast. Sparkle’s own generator signs each archive and produces its metadata. The Pages script retains all published entries and uses Sparkle to sign the aggregate feed with embedded release notes.

The [manual validation plan](../Tests/Manual-Validation.md) covers installation and relaunch from a separate HTTPS staging feed before production is authorised. [Sparkle publishing](https://sparkle-project.org/documentation/publishing/) · [Sparkle customisation](https://sparkle-project.org/documentation/customization/)
