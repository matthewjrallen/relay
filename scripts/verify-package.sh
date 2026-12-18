#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# -eq 1 && "$1" = /* ]] || { echo "Usage: $0 ABSOLUTE_PACKAGE_PATH" >&2; exit 2; }
package=$1
version=$(plutil -extract CFBundleShortVersionString raw Config/Info.plist)
temp=$(mktemp -d)
mounted=
cleanup() {
    if [[ -n "$mounted" ]]; then hdiutil detach "$temp/volume" >&2 || return; fi
    rm -rf "$temp"
}
trap cleanup EXIT

verify_app() {
    local app=$1 info="$1/Contents/Info.plist" key arch
    codesign --verify --deep --strict --all-architectures "$app"
    codesign --display --verbose=2 "$app" 2>&1 | awk '/^Signature=adhoc$/ { found=1 } END { exit !found }'
    test -s "$app/Contents/Resources/Assets.car"
    test -s "$app/Contents/Resources/MenuIcon.pdf"
    test "$(plutil -extract RelayDistribution raw "$info")" = ad-hoc
    for key in CFBundleIdentifier CFBundleShortVersionString CFBundleVersion LSMinimumSystemVersion \
        SUFeedURL SUPublicEDKey SURequireSignedFeed SUVerifyUpdateBeforeExtraction; do
        test "$(plutil -extract "$key" raw "$info")" = "$(plutil -extract "$key" raw Config/Info.plist)"
    done
    lipo "$app/Contents/MacOS/Relay" -verify_arch arm64 x86_64
    lipo "$app/Contents/Frameworks/Sparkle.framework/Sparkle" -verify_arch arm64 x86_64
    for arch in arm64 x86_64; do
        xcrun vtool -arch "$arch" -show-build "$app/Contents/MacOS/Relay" |
            awk '/minos 26\.0$/ { found=1 } END { exit !found }'
    done
}

(cd "$package" && shasum -a 256 -c SHA256SUMS.txt)
ditto -x -k "$package/Relay-$version.zip" "$temp/unpacked"
verify_app "$temp/unpacked/Relay.app"
hdiutil verify "$package/Relay-$version.dmg"
mkdir "$temp/volume"
hdiutil attach -readonly -nobrowse -mountpoint "$temp/volume" "$package/Relay-$version.dmg"
mounted=1
test "$(readlink "$temp/volume/Applications")" = /Applications
verify_app "$temp/volume/Relay.app"
cmp "$temp/volume/Relay.app/Contents/MacOS/Relay" "$temp/unpacked/Relay.app/Contents/MacOS/Relay"
printf 'Verified the Universal ad hoc app in the ZIP and drag-to-Applications DMG.\n'
