#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/module-cache
export CLANG_MODULE_CACHE_PATH=${CLANG_MODULE_CACHE_PATH:-"$PWD/.build/module-cache"}
export SWIFTPM_MODULECACHE_OVERRIDE=${SWIFTPM_MODULECACHE_OVERRIDE:-"$PWD/.build/module-cache"}
swift run --disable-sandbox RelayCoreTests
swift build --disable-sandbox --product Relay
swiftc -swift-version 6 Sources/Relay/PopoverPlacement.swift Tests/Integration/PopoverPlacementTests.swift \
    -o .build/relay-popover-placement-tests
.build/relay-popover-placement-tests
python3 -m unittest discover -s Tests -p 'test_*.py'
