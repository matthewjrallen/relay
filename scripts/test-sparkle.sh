#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app=${1:-dist/Relay.app}
frameworks="$app/Contents/Frameworks"
[[ -d "$frameworks/Sparkle.framework" ]] || { echo "Build Relay before running this test." >&2; exit 1; }
umask 077
work=$(mktemp -d)
server=
cleanup() {
    if [[ -n "$server" ]]; then
        kill "$server" 2>/dev/null || true
        wait "$server" 2>/dev/null || true
    fi
    rm -rf "$work"
}
trap cleanup EXIT
mkdir -p .build/module-cache
export CLANG_MODULE_CACHE_PATH="$PWD/.build/module-cache"
fixture="$work/RelayUpdateProbe.app"
mkdir -p "$fixture/Contents"/{MacOS,Frameworks}
ditto "$frameworks/Sparkle.framework" "$fixture/Contents/Frameworks/Sparkle.framework"
swiftc -swift-version 6 -parse-as-library -target "$(uname -m)-apple-macos26.0" -F "$frameworks" \
    -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' Tests/Integration/SparkleChannels.swift \
    -o "$fixture/Contents/MacOS/RelayUpdateProbe"
probe="$fixture/Contents/MacOS/RelayUpdateProbe"
public_key=$("$probe" make-test-key "$work/test.private-key")

python3 - "$work" <<'PY' &
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import sys
root = Path(sys.argv[1])
# Serve only the feed. The temporary signing key and app are outside this directory.
site = root / "site"
site.mkdir()
with ThreadingHTTPServer(("127.0.0.1", 0), partial(SimpleHTTPRequestHandler, directory=site)) as server:
    port = root / "port"
    port.write_text(str(server.server_port))
    server.serve_forever()
PY
server=$!
for attempt in $(seq 1 40); do
    if [[ -s "$work/port" ]]; then break; fi
    sleep 0.05
done
port=$(cat "$work/port")

cat > "$work/site/appcast.xml" <<XML
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
<channel><title>Relay Test Feed</title>
<item><title>Pre-release</title><sparkle:channel>prerelease</sparkle:channel>
<sparkle:version>3</sparkle:version><sparkle:shortVersionString>1.2.0</sparkle:shortVersionString>
<enclosure url="http://127.0.0.1:$port/prerelease.zip" length="42" type="application/octet-stream" /></item>
<item><title>Stable</title><sparkle:version>2</sparkle:version><sparkle:shortVersionString>1.1.0</sparkle:shortVersionString>
<enclosure url="http://127.0.0.1:$port/stable.zip" length="42" type="application/octet-stream" /></item>
</channel></rss>
XML
RELAY_SPARKLE_PRIVATE_KEY=$(cat "$work/test.private-key") scripts/sparkle.sh sign_update "$work/site/appcast.xml"
rm "$work/test.private-key"

info="$fixture/Contents/Info.plist"
cat > "$info" <<XML
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.matthewjrallen.relay.channelprobe.$port</string>
<key>CFBundleName</key><string>Relay Update Probe</string>
<key>CFBundleExecutable</key><string>RelayUpdateProbe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>LSUIElement</key><true/>
<key>SUFeedURL</key><string>http://127.0.0.1:$port/appcast.xml</string>
<key>SUPublicEDKey</key><string>$public_key</string>
<key>SURequireSignedFeed</key><true/>
<key>SUVerifyUpdateBeforeExtraction</key><true/>
<key>SUEnableAutomaticChecks</key><false/>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
XML
codesign --force --sign - "$fixture"
"$probe" stable 2
"$probe" prerelease 3
plutil -replace CFBundleVersion -string 3 "$info"
plutil -replace CFBundleShortVersionString -string 1.2.0 "$info"
codesign --force --sign - "$fixture"
"$probe" stable none
