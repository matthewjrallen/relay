#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

output=${RELAY_OUTPUT_DIR:-"$PWD/dist"}
identity=${APPLE_SIGNING_IDENTITY:--}
case ${1:-universal} in
    universal) arches=(arm64 x86_64) ;;
    arm64|x86_64) arches=("$1") ;;
    *) echo "Usage: $0 [universal|arm64|x86_64]" >&2; exit 2 ;;
esac
if [[ "$identity" != - && "$identity" != "Developer ID Application:"* ]]; then
    echo "Use a Developer ID Application identity for distribution." >&2
    exit 1
fi
mkdir -p "$output" .build/module-cache
export CLANG_MODULE_CACHE_PATH=${CLANG_MODULE_CACHE_PATH:-"$PWD/.build/module-cache"}
export SWIFTPM_MODULECACHE_OVERRIDE=${SWIFTPM_MODULECACHE_OVERRIDE:-"$PWD/.build/module-cache"}
stage=$(mktemp -d "$output/.build.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Relay.app"
contents="$app/Contents"
mkdir -p "$contents"/{MacOS,Resources,Frameworks}
cp Config/Info.plist "$contents/Info.plist"
distribution=ad-hoc
if [[ "$identity" != - ]]; then distribution=developer-id; fi
plutil -insert RelayDistribution -string "$distribution" "$contents/Info.plist"

# The optional staging feed is isolated by bundle identifier and cannot be packaged for production.
if [[ -n "${RELAY_TEST_FEED:-}" ]]; then
    [[ "$identity" == - && "$RELAY_TEST_FEED" =~ ^https://[A-Za-z0-9.-]+/[^[:space:]]*appcast\.xml$ ]]
    [[ "${RELAY_TEST_BUILD:-}" =~ ^[1-9][0-9]*$ ]]
    case "$(printf '%s' "$RELAY_TEST_FEED" | tr '[:upper:]' '[:lower:]')" in
        https://relay.matthewallen.me/*|https://matthewjrallen.github.io/*)
            echo "Use an isolated HTTPS staging host." >&2
            exit 2
            ;;
    esac
    [[ "${RELAY_TEST_PUBLIC_KEY:-}" =~ ^[A-Za-z0-9+/]{43}=$ ]]
    test "$RELAY_TEST_PUBLIC_KEY" != "$(plutil -extract SUPublicEDKey raw Config/Info.plist)"
    plutil -replace CFBundleIdentifier -string io.github.matthewjrallen.relay.upgradetest "$contents/Info.plist"
    plutil -replace CFBundleVersion -string "$RELAY_TEST_BUILD" "$contents/Info.plist"
    plutil -replace SUFeedURL -string "$RELAY_TEST_FEED" "$contents/Info.plist"
    plutil -replace SUPublicEDKey -string "$RELAY_TEST_PUBLIC_KEY" "$contents/Info.plist"
elif [[ -n "${RELAY_TEST_BUILD:-}${RELAY_TEST_PUBLIC_KEY:-}" ]]; then
    echo "Set RELAY_TEST_FEED when configuring a staging build." >&2
    exit 2
fi

build=(swift build --disable-sandbox --build-system swiftbuild -c release)
slices=()
for arch in "${arches[@]}"; do
    "${build[@]}" --arch "$arch" --product Relay >&2
    bin=$("${build[@]}" --arch "$arch" --show-bin-path)
    cp "$bin/Relay" "$stage/Relay-$arch"
    slices+=("$stage/Relay-$arch")
done
lipo -create "${slices[@]}" -output "$contents/MacOS/Relay"

sparkle=.build/artifacts/relay/Sparkle
if [[ ${RELAY_LOCAL_SPARKLE:-} == 1 ]]; then sparkle=.deps/sparkle; fi
framework="$contents/Frameworks/Sparkle.framework"
ditto "$sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$framework"
cp "$sparkle/LICENSE" "$contents/Resources/Sparkle-LICENSE.txt"
cp LICENSE "$contents/Resources/LICENSE.txt"
swift scripts/draw-icons.swift "$stage/art"
iconutil --convert icns --output "$contents/Resources/Relay.icns" "$stage/art/Relay.iconset"
cp "$stage/art/MenuIcon.pdf" "$contents/Resources/"
if xcrun --find actool >/dev/null 2>&1; then
    xcrun actool --compile "$contents/Resources" --platform macosx --minimum-deployment-target 26.0 \
        --app-icon Relay --target-device mac --output-partial-info-plist "$stage/icon.plist" Resources/Relay.icon >&2
    plutil -replace CFBundleIconName -string Relay "$contents/Info.plist"
elif [[ "$identity" != - || ${RELAY_REQUIRE_MODERN_ICON:-0} == 1 ]]; then
    echo "Xcode 26 or newer is required to compile the public app’s layered icon." >&2
    exit 1
fi
plutil -lint "$contents/Info.plist" >&2

sign=(codesign --force --sign "$identity")
if [[ "$identity" != - ]]; then sign+=(--timestamp --options runtime); fi
"${sign[@]}" "$framework/Versions/Current/Autoupdate"
while IFS= read -r -d '' bundle; do
    "${sign[@]}" "$bundle"
done < <(find "$framework/Versions" -depth -type d \( -name '*.app' -o -name '*.xpc' \) -print0)
"${sign[@]}" "$framework/Versions/Current"
"${sign[@]}" "$app"
codesign --verify --deep --strict "$app"
for arch in "${arches[@]}"; do
    lipo "$contents/MacOS/Relay" -verify_arch "$arch"
    lipo "$framework/Sparkle" -verify_arch "$arch"
done
if [[ -e "$output/Relay.app" ]]; then
    echo "An app already exists in $output. Select a fresh RELAY_OUTPUT_DIR." >&2
    exit 1
fi
mv "$app" "$output/Relay.app"
printf '%s\n' "$output/Relay.app"
