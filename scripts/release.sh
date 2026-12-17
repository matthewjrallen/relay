#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tag=${1:-}
channel=${2:-}
[[ "$tag" =~ ^v[1-9][0-9]*\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]
[[ "$channel" == stable || "$channel" == prerelease ]]
[[ "$tag" != v1.0.0 || "$channel" == stable ]]
[[ "$tag" == "v$(plutil -extract CFBundleShortVersionString raw Config/Info.plist)" ]]
[[ "$(plutil -extract CFBundleVersion raw Config/Info.plist)" =~ ^[1-9][0-9]*$ ]]
[[ -z "$(git status --porcelain)" ]] || { echo "Commit the release changes first." >&2; exit 1; }
: "${APPLE_SIGNING_IDENTITY:?Configure Developer ID signing.}"
: "${APPLE_NOTARY_PROFILE:?Configure a notarisation profile.}"
[[ "$APPLE_SIGNING_IDENTITY" == "Developer ID Application:"* ]]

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
scripts/package.sh "$destination"
python3 scripts/appcast.py prepare "$tag" "$channel" "$destination"
printf 'Prepared signed assets in %s\n' "$destination"
