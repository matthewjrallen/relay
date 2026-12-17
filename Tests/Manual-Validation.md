# Manual validation

Use disposable text such as `https://example.com/relay?mode=test`. Keep real clipboard content out of screen captures, issue reports and logs.

| Area | Check |
| --- | --- |
| Copy, trigger, scan | From another app, copy text and activate the Generate shortcut. Scan the QR on an iPhone with Camera. Repeat with a URL, emoji, newline and a dense code. Dismiss with Escape and click outside. |
| Appearance | Switch between light and dark, the system Liquid Glass options and different accent colours. Enable Reduce Transparency, Increase Contrast and Reduce Motion in turn. Confirm QR black and white stays readable. Check the template glyph at standard and Retina scaling and the app icon in Finder and About. |
| Keyboard and VoiceOver | Navigate each segmented mode, editor, menus, export dialog and Settings with the keyboard. Verify labels, focus and VoiceOver reading order. |
| Global shortcuts | Test all three shortcuts from Finder with Relay in the background. Record Hyperkey and a second shortcut. Attempt an existing system or Relay combination and verify feedback. Restore defaults, quit and relaunch. |
| Enlarged QR | Enlarge and resize on primary and secondary displays, including a 1× display if available. Move between monitors and full-screen Spaces. Verify Escape, floating level, copy, export and both dismissal preferences. |
| Decode | Paste, drag and import an image of one QR and then two QRs. Select each result. Verify unavailable and malformed input feedback and explicit URL opening. |
| Launch at login | Install in Applications. Enable Launch at login, verify the Login Items entry, sign out and in, and confirm the menu bar icon. Repeat after disabling. |
| Update lifecycle | Install an older staged build and check for updates. Verify release notes, install, relaunch, preserved preferences and a rejected tampered archive. Check unavailable feed handling and automatic preferences. |
| Channel isolation | With a newer pre-release and a lower eligible stable update in the same feed, Stable offers only stable. Pre-release offers the latest eligible update. Change back to Stable while running the newest pre-release and confirm no downgrade. |

## Staged update test

Run `scripts/test-sparkle.sh` after a Universal build to check Sparkle’s real update selection over a signed loopback feed. The test uses a disposable signing key and verifies Stable, Pre-release and the no-downgrade case.

Use an isolated HTTPS host and an isolated app identity on a clean test Mac. Build two ad hoc Universal apps with the same staging feed using `RELAY_TEST_FEED=https://test-host/path/appcast.xml RELAY_TEST_BUILD=1001 scripts/build-app.sh` and build 1002 in a separate `RELAY_OUTPUT_DIR`. The testing bundle ID is `io.github.matthewjrallen.relay.upgradetest`. For a Developer ID rehearsal, use a disposable release checkout and staging configuration with the same signing identity for both builds. Keep the staging configuration and assets off of production refs and Pages.

ZIP the staged apps with `ditto -c -k --sequesterRsrc --keepParent`. Use `scripts/sparkle.sh generate_appcast --maximum-deltas 0` with the staged archive directory and the correct HTTPS download prefix. Use `--channel prerelease` for a pre-release item. Re-run the generator with each intended item, keeping all entries with `--maximum-versions 0`. Deploy the signed feed and archives to the staging host. Install A, offer B, and run the update lifecycle and isolation checks above using the staged site. Verify on macOS 26 with both Apple Silicon and Intel when available.
