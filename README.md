# Relay

Relay is a native macOS menu bar utility for sending text and links between devices with QR codes. Requires **macOS 26 or later** on Apple Silicon or Intel.

1. Copy a link or text.
2. Press **⌃⌥⇧⌘G**, or click Relay in the menu bar.
3. Scan the QR code with your phone’s camera.
4. Press Escape or click outside Relay to dismiss it.

**Quick** turns the clipboard into a QR code. **Create** encodes text as you type. Both can copy a PNG, save it to disk, or enlarge it in a resizable window. **Decode** reads QR codes from clipboard images, imported files or images dropped on the panel. Choose a result when several codes are present. HTTP and HTTPS links open only when you choose **Open URL**.

Configure shortcuts, launch at login, clipboard access, dismissal, PNG size, error correction and updates under **Settings** in the Relay menu. The default shortcuts use Control + Option + Shift + Command with **R** to open Relay, **G** to generate, or **D** to decode a clipboard image.

All QR processing happens locally. Relay reads the clipboard on invocation or when you request it. Payloads stay in memory for the session. Preferences are saved locally. Network access is used for Sparkle updates and links you choose to open.

## Install and build

Download the Universal DMG from [GitHub Releases](https://github.com/matthewjrallen/relay/releases) when available. Open it and drag Relay to Applications.

Use Xcode 26 or newer for the release toolchain. The macOS Command Line Tools with Swift Build can build a local app using the bundled fallback icon.

```sh
scripts/test.sh
scripts/build-app.sh
open dist/Relay.app
```

The local build uses ad hoc signing. The release workflow supports ad hoc and notarised Developer ID distribution. Ad hoc downloads are unnotarised and macOS Gatekeeper may block them. Both release modes use Sparkle EdDSA. See [release setup](docs/RELEASING.md), the [manual test plan](Tests/Manual-Validation.md) and the [roadmap](ROADMAP.md).

Relay is developed by Matthew Allen and distributed under the [MIT licence](LICENSE). Software updates use [Sparkle](https://sparkle-project.org/).
