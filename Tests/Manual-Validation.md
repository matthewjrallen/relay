# Manual validation

Use disposable text such as `https://example.com/relay?mode=test`. Keep real clipboard content out of screen captures, issue reports and logs.

| Area | Check |
| --- | --- |
| Copy, trigger, scan | Launch the app copied into Applications. From another app, copy `Relay QR test`, then `https://example.com/a%20b?x=%2B#fragment`. Trigger Generate for each and scan on a second device. Compare the decoded text and the complete URL, including escapes and fragment. Repeat with emoji, newline and a dense code. Dismiss with Escape and click outside. |
| First launch | Download the DMG in a browser on a clean Mac. Leave quarantine intact. Record what happens on opening the DMG, dragging Relay to Applications and launching Relay. Record any Gatekeeper prompt or block separately from the app's code-signature verification. |
| Appearance | Switch between light and dark, the system Liquid Glass options and different accent colours. Enable Reduce Transparency, Increase Contrast and Reduce Motion in turn. Confirm QR black and white stays readable. Check the template glyph at standard and Retina scaling and the app icon in Finder and About. |
| Menu bar controls | With another app active, left-click Relay and confirm the QR panel stays open on the first click. Confirm Quick, Create and Decode are all visible with both an empty clipboard and a generated QR code. Switch modes and reopen the panel, checking that the header and arrow stay below the icon through size changes. Check on a second display when available. Right-click and Control-click the icon from both the open and closed panel states and check the native Settings and Quit menu. |
| Keyboard and VoiceOver | Navigate each segmented mode, editor, menus, export dialog and Settings with the keyboard. Verify labels, focus and VoiceOver reading order. |
| Global shortcuts | Start with fresh preferences and verify all three actions are unassigned. Record a shortcut and test it from Finder. Attempt a duplicate and verify the message. Quit and relaunch to confirm the recorded shortcut is preserved. Restore Default Shortcuts and verify all three return to Unassigned. |
| Enlarged QR | Enlarge and resize on primary and secondary displays, including a 1× display if available. Move between monitors and full-screen Spaces. Verify Escape, floating level, copy, export and both dismissal preferences. |
| Decode | Paste, drag and import an image of one QR and then two QRs. Select each result. Verify unavailable and malformed input feedback and explicit URL opening. |
| Launch at login | Install in Applications. Enable Launch at login, verify the Login Items entry, sign out and in, and confirm the menu bar icon. Repeat after disabling. |
| Update lifecycle | Install an older staged build and check for updates. Verify release notes, install, relaunch, preserved preferences and a rejected tampered archive. Check unavailable feed handling and automatic preferences. |
| Channel isolation | With a newer pre-release and a lower eligible stable update in the same feed, Stable offers only stable. Pre-release offers the latest eligible update. Change back to Stable while running the newest pre-release and confirm no downgrade. |

## Staged update test

Run `scripts/test-sparkle.sh` after a Universal build to check Sparkle’s real update selection over a signed loopback feed. The test uses a disposable signing key and verifies Stable, Pre-release and the no-downgrade case.

Use a clean Mac test account, an isolated HTTPS host with trusted TLS, and a disposable EdDSA key. Keep the staging private key outside the served directory. The staged app has its own bundle ID and only accepts that key. The loopback channel test above checks candidate selection. Use the staging procedure to test download, installation and relaunch as well.

```sh
umask 077
stage=$(mktemp -d)
mkdir "$stage/site"
staging_url=https://test-host/path
staging_public_key=$(swift -e '
import CryptoKit
import Foundation
let key = Curve25519.Signing.PrivateKey()
try key.rawRepresentation.base64EncodedData().write(
    to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .withoutOverwriting)
print(key.publicKey.rawRepresentation.base64EncodedString())
' "$stage/staging.private-key")

for build in 1001 1002 1003; do
    RELAY_TEST_FEED="$staging_url/appcast.xml" RELAY_TEST_PUBLIC_KEY="$staging_public_key" \
        RELAY_TEST_BUILD="$build" RELAY_OUTPUT_DIR="$stage/$build" scripts/build-app.sh
done
for build in 1002 1003; do
    ditto -c -k --sequesterRsrc --keepParent "$stage/$build/Relay.app" "$stage/site/Relay-$build.zip"
done
RELAY_SPARKLE_PRIVATE_KEY=$(< "$stage/staging.private-key") scripts/sparkle.sh generate_appcast \
    --maximum-deltas 0 --maximum-versions 0 --download-url-prefix "$staging_url/" \
    --versions 1002 "$stage/site"
RELAY_SPARKLE_PRIVATE_KEY=$(< "$stage/staging.private-key") scripts/sparkle.sh generate_appcast \
    --maximum-deltas 0 --maximum-versions 0 --download-url-prefix "$staging_url/" \
    --versions 1003 --channel prerelease "$stage/site"
```

Inspect the appcast for unchannelled build 1002 and `prerelease` build 1003. Upload only the signed appcast and ZIPs from `site` to the test host. Keep the production Pages site and GitHub Releases out of this test.

1. Install build 1001 in Applications in the test account. Set a recognisable preference. In Stable, confirm Sparkle offers 1002. Install it, confirm Relay relaunches as build 1002, and check that the preference was kept.
2. Select Pre-release and verify build 1003 is offered. Serve an altered copy of its ZIP of the same length at the same URL, keeping the original signed appcast. Confirm Sparkle refuses installation and build 1002 stays installed. Restore the original ZIP before proceeding.
3. Install the valid build 1003 and verify it relaunches. Switch to Stable, then confirm no downgrade is offered. Record the hardware and macOS version. Repeat on Intel when available.
