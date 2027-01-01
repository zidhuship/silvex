#!/bin/sh
# Compare raw finest-level motion vectors against a pre-change commit.
set -eu
cd "$(dirname "$0")/../../.."
base=${1:?usage: fg-still.sh BASE_COMMIT [verify|timing]}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git show "$base:tools/metal/bridge/fg-settle-source.h" > "$tmp/before.h"
xcrun clang -O2 -fobjc-arc -framework Foundation -framework Metal -I"$tmp" \
    tools/metal/tests/fg-still.m -o "$tmp/test"
"$tmp/test" "${2:-verify}"
