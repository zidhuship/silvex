#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Offscreen Smart 2x test. Requires macOS 26+, Metal 4 and the command line tools.
set -eu
case "${1:-verify}" in
    verify|timing) mode=${1:-verify} ;;
    *) echo "usage: $0 [verify|timing]" >&2; exit 2 ;;
esac
cd "$(dirname "$0")/../../.."
out=$(mktemp -d "${TMPDIR:-/tmp}/fg-contact.XXXXXXXX")
echo "Results in $out" >&2
xcrun clang -O2 -fobjc-arc -mmacosx-version-min=26.0 -framework Foundation -framework Metal \
    tools/metal/tests/fg-contact.m -o "$out/fg-contact"
cd "$out"
./fg-contact "$mode" > "$mode.csv"
cat "$mode.csv"
