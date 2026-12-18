#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tag=${1:-}
channel=${2:-}
distribution=${3:-ad-hoc}
if [[ $# -lt 2 || $# -gt 3 ]]; then
    echo "Usage: $0 vX.Y.Z stable|prerelease [developer-id|ad-hoc]" >&2
    exit 2
fi
[[ "$tag" =~ ^v[1-9][0-9]*\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]
[[ "$channel" == stable || "$channel" == prerelease ]]
[[ "$tag" != v1.0.0 || "$channel" == stable ]]
[[ "$tag" != v1.0.0 || "$distribution" == ad-hoc ]]
[[ "$tag" == "v$(plutil -extract CFBundleShortVersionString raw Config/Info.plist)" ]]
[[ "$(plutil -extract CFBundleVersion raw Config/Info.plist)" =~ ^[1-9][0-9]*$ ]]
[[ -z "$(git status --porcelain)" ]] || { echo "Commit the release changes first." >&2; exit 1; }
case "$distribution" in
    developer-id)
        : "${APPLE_SIGNING_IDENTITY:?Configure Developer ID signing.}"
        : "${APPLE_NOTARY_PROFILE:?Configure a notarisation profile.}"
        [[ "$APPLE_SIGNING_IDENTITY" == "Developer ID Application:"* ]]
        ;;
    ad-hoc) export APPLE_SIGNING_IDENTITY=- ;;
    *) echo "Select developer-id or ad-hoc distribution." >&2; exit 2 ;;
esac
if ! xcrun --find actool >/dev/null 2>&1; then
    echo "Select Xcode 26 or newer to compile the production icon." >&2
    exit 1
fi

# Check the signing identity before doing a production build.
scripts/verify-tool.sh
key=$(plutil -extract SUPublicEDKey raw Config/Info.plist)
probe=$(mktemp -d)
trap 'rm -rf "$probe"' EXIT
printf 'Relay signing preflight\n' > "$probe/check"
signature=$(scripts/sparkle.sh sign_update -p "$probe/check")
.build/relay-verify-signature "$key" "$signature" "$probe/check"

scripts/test.sh
destination="$PWD/dist/${tag#v}"
RELAY_REQUIRE_MODERN_ICON=1 scripts/package.sh "$destination"
if [[ "$distribution" == ad-hoc ]]; then scripts/verify-package.sh "$destination"; fi
python3 scripts/appcast.py prepare "$tag" "$channel" "$destination"
printf 'Prepared signed assets in %s\n' "$destination"
