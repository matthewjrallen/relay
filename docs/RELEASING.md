# Releasing Relay

Relay's bundle ID is `io.github.matthewjrallen.relay` and it requires macOS 26 or later. Use full Xcode 26 or newer for release builds. The Universal app uses ad hoc application signing and the DMG is unnotarised. Gatekeeper may block first launch. Sparkle 2.10.1 separately verifies both the appcast and the update ZIP, including archive verification before extraction.

## One-time setup

1. In [Relay’s Pages settings](https://github.com/matthewjrallen/relay/settings/pages), select **GitHub Actions**, set `relay.matthewallen.me` and enable **Enforce HTTPS** after GitHub issues the certificate. The DNS-only Cloudflare CNAME points to `matthewjrallen.github.io`. Keep `https://matthewjrallen.github.io/relay/appcast.xml` in installed copies. It must redirect over HTTPS to `https://relay.matthewallen.me/appcast.xml`. Before the initial deployment, use `python3 scripts/appcast.py preflight --allow-missing` to validate the route even if the file returns 404. After deployment, run preflight with no flag. If GitHub returns an HTTP redirect, check DNS, certificate status and **Enforce HTTPS** before retrying.

2. In **Settings → Environments**, limit `production` and `github-pages` to `main`. Configure reviewers and protect version tags according to repository policy.
3. Confirm that `RELAY_SPARKLE_PRIVATE_KEY` is an environment secret in `production`. A listed name does not verify its value. If the secret is missing or the release signing probe rejects it, restore the original key and, from an authorised Mac, send an existing encrypted-volume backup directly to GitHub CLI on standard input. This keeps it out of terminal output, command arguments and the clipboard.

```sh
gh secret set RELAY_SPARKLE_PRIVATE_KEY --repo matthewjrallen/relay --env production \
  < /path/to/mounted-encrypted-backup/relay.private-key
```

The pinned public key belongs to the dedicated `relay` account in Keychain. Compare the public key locally without exporting the private key.

```sh
relay_public_key=$(scripts/sparkle.sh generate_keys -p) &&
  test "$relay_public_key" = "$(plutil -extract SUPublicEDKey raw Config/Info.plist)"
```

If the identity is missing, unlock the original login Keychain or restore the original export from encrypted storage with `scripts/sparkle.sh generate_keys -f /path/to/encrypted-volume/relay.private-key`. Repeat the comparison. If neither is available, pause publication and recover the original signing identity. Preserve two protected backups. To make a backup, use `umask 077` and `scripts/sparkle.sh generate_keys -x /path/to/encrypted-volume/relay.private-key`. Keep exports off the repository and unencrypted storage. The release script signs a challenge and verifies it with the pinned key before packaging.

## Prepare and publish

1. Set the version and strictly increasing build in `Config/Info.plist` and add the changelog entry. Run `scripts/test.sh` and `scripts/release.sh vX.Y.Z stable ad-hoc` with the actual tag and full Xcode selected. The latter prepares and verifies assets under `dist/X.Y.Z` without publishing. Run the [manual validation plan](../Tests/Manual-Validation.md) and record the staged update and freshly downloaded DMG results.
2. Merge the reviewed PR from `release/X.Y.Z` into `main`. Publication requires explicit authorisation. Fetch `main`, then annotate the reviewed release PR's merge commit and push only that tag. Substitute the release's tag and PR number below.

   ```sh
   release_tag=vX.Y.Z
   release_pr=PR_NUMBER
   git fetch origin main
   release_commit=$(gh pr view "$release_pr" --repo matthewjrallen/relay --json mergeCommit --jq .mergeCommit.oid)
   git merge-base --is-ancestor "$release_commit" origin/main &&
     git tag -a "$release_tag" "$release_commit" -m "Relay ${release_tag#v}" &&
     git push origin "refs/tags/$release_tag"
   ```

3. Dispatch **Release Relay** on `main` with mode `publish`, the release tag, channel `stable` and distribution `ad-hoc`.

   ```sh
   gh workflow run release.yml --repo matthewjrallen/relay --ref main \
     -f mode=publish -f tag="$release_tag" -f channel=stable -f distribution=ad-hoc
   ```

   Wait for the prepare, deploy and verify jobs. The workflow checks the tag and key, tests and packages the app, signs and verifies the ZIP and appcast, publishes GitHub Releases assets and deploys Pages. Check the GitHub release, signed appcast and download site for the ad hoc, unnotarised and Gatekeeper disclosures.
4. To promote the newest pre-release after approval, dispatch **promote** with its tag. The workflow verifies existing assets, updates the GitHub pre-release flag and publishes an updated signed feed without rebuilding or overwriting the release assets. The identical build is available to Stable users after promotion. Switching an installed pre-release back to Stable waits for a newer eligible build.
5. Use **deploy** to retry Pages for already published releases without republishing binaries. If a draft remains after a failure, inspect its assets before discarding or completing it. The workflow refuses to overwrite existing assets.

## Verify after publishing

From the release checkout, run `scripts/verify-tool.sh` and then `python3 scripts/appcast.py verify-live`. It requires HTTP 200 over HTTPS, compares both feed routes, verifies the feed and ZIP signatures with the pinned key, downloads the public DMGs and ZIPs over HTTPS, verifies their checksums, and compares the feed items with GitHub Releases metadata. Open the download site and download the Stable DMG in a browser on a clean Mac. Record the DMG and first-launch Gatekeeper behaviour with quarantine intact. Apple documents the approval flow in Privacy & Security. [Apple Mac User Guide](https://support.apple.com/en-gb/guide/mac-help/mh40616/mac)

The signed appcast retains all published entries. Stable items omit `sparkle:channel`. Every pre-release item carries `prerelease` and Sparkle excludes it for Stable clients. A user who switches from a newer pre-release back to Stable waits for a newer eligible version.

The [manual validation plan](../Tests/Manual-Validation.md) covers installation and relaunch from a separate HTTPS staging feed before production is authorised. [Sparkle publishing](https://sparkle-project.org/documentation/publishing/) · [Sparkle customisation](https://sparkle-project.org/documentation/customization/)
