#!/bin/bash
# Run from the repository root. Pass a CI secret on stdin, or use the login Keychain locally.
set -euo pipefail
if [[ ${RELAY_LOCAL_SPARKLE:-} == 1 ]]; then
    tools=.deps/sparkle/bin
else
    tools=.build/artifacts/relay/Sparkle/bin
    if [[ ! -x "$tools/sign_update" ]]; then
        mkdir -p .build/module-cache
        CLANG_MODULE_CACHE_PATH="$PWD/.build/module-cache" SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/module-cache" \
            swift package resolve >&2
    fi
fi
tool=$1
shift
case "$tool" in generate_appcast|generate_keys|sign_update) ;; *) exit 2 ;; esac
if [[ "$tool" != generate_keys && -n "${RELAY_SPARKLE_PRIVATE_KEY:-}" ]]; then
    printf '%s' "$RELAY_SPARKLE_PRIVATE_KEY" | env -u RELAY_SPARKLE_PRIVATE_KEY "$tools/$tool" --ed-key-file - "$@"
else
    "$tools/$tool" --account relay "$@"
fi
