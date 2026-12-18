#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tag=${1:-}
[[ "$tag" =~ ^v[1-9][0-9]*\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]
[[ "$(git remote get-url origin)" =~ github\.com[:/]matthewjrallen/relay(\.git)?$ ]]
commit=$(git rev-parse --verify "refs/tags/$tag^{commit}")
git merge-base --is-ancestor "$commit" origin/main
gh api "repos/matthewjrallen/relay/commits/$commit/pulls" | python3 -c '
import json, sys
commit, version = sys.argv[1:]
pulls = json.load(sys.stdin)
if not any(p["merged_at"] and p["merge_commit_sha"] == commit
           and p["base"]["ref"] == "main" and p["head"]["ref"] == f"release/{version}"
           and p["head"]["repo"] and p["head"]["repo"]["full_name"] == "matthewjrallen/relay"
           for p in pulls):
    sys.exit("Tag the reviewed release PR merge commit on main.")
' "$commit" "${tag#v}"
printf '%s\n' "$commit"
