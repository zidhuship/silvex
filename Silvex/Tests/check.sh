#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
tmp=$(mktemp -d "$PWD/build/test.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
swiftc -parse-as-library -swift-version 5 -target arm64-apple-macos15.0 \
  -module-cache-path "$PWD/build/ModuleCache" \
  Source/App/{AppInstall,Earlier,Finding,Language,SelfUpdate,Store,Uninstall,Updates}.swift Source/Bottles/*.swift Source/Files/*.swift \
  Source/Play/*.swift Source/Settings/{OwnKeys,Profiles,Share}.swift Source/Setup/{Installer,SetupProgress}.swift Tests/Checks.swift -o "$tmp/check"
# A home of its own: no test can reach the files of the Silvex that is installed here.
mkdir -p "$tmp/home"
HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" "$tmp/check" "$tmp"
