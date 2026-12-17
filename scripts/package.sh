#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# -eq 1 && "$1" = /* ]] || { echo "Usage: $0 ABSOLUTE_OUTPUT_PATH" >&2; exit 2; }
output=$1
[[ ! -e "$output" ]] || { echo "Choose a new package directory." >&2; exit 1; }
mkdir -p "$(dirname "$output")"
stage=$(mktemp -d "$(dirname "$output")/.package.XXXXXX")
trap 'rm -rf "$stage"' EXIT

if [[ -n "${RELAY_TEST_FEED:-}" ]]; then echo "Use build-app.sh for test feeds." >&2; exit 2; fi
app=$(RELAY_OUTPUT_DIR="$stage/build" scripts/build-app.sh)
info="$app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$info")
identity=${APPLE_SIGNING_IDENTITY:--}
notarise() {
    : "${APPLE_NOTARY_PROFILE:?Set APPLE_NOTARY_PROFILE for Developer ID packaging.}"
    local args=(--keychain-profile "$APPLE_NOTARY_PROFILE")
    if [[ -n "${APPLE_NOTARY_KEYCHAIN:-}" ]]; then args+=(--keychain "$APPLE_NOTARY_KEYCHAIN"); fi
    xcrun notarytool submit "$1" "${args[@]}" --wait >&2
}

if [[ "$identity" != - ]]; then
    ditto -c -k --sequesterRsrc --keepParent "$app" "$stage/notary.zip"
    notarise "$stage/notary.zip"
    xcrun stapler staple "$app" >&2
    xcrun stapler validate "$app" >&2
fi

mkdir "$stage/volume" "$stage/assets"
ditto "$app" "$stage/volume/Relay.app"
ln -s /Applications "$stage/volume/Applications"
dmg="$stage/assets/Relay-$version.dmg"
hdiutil create -fs HFS+ -format UDZO -volname Relay -srcfolder "$stage/volume" "$dmg" >&2
if [[ "$identity" != - ]]; then
    codesign --sign "$identity" --timestamp "$dmg"
    notarise "$dmg"
    xcrun stapler staple "$dmg" >&2
    xcrun stapler validate "$dmg" >&2
fi
hdiutil verify "$dmg" >&2
ditto -c -k --sequesterRsrc --keepParent "$app" "$stage/assets/Relay-$version.zip"
(
    cd "$stage/assets"
    shasum -a 256 "Relay-$version.dmg" "Relay-$version.zip" > SHA256SUMS.txt
    shasum -a 256 -c SHA256SUMS.txt >&2
)
mv "$stage/assets" "$output"
