#!/bin/bash
# Checks reading WSJT-X's UDP messages (Sources/WSJTX) with made-up
# messages: no WSJT-X needed.
#   bash tools/check-wsjtx.sh
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
xcrun swiftc Sources/Activity/*.swift -swift-version 5 Sources/Model/*.swift Sources/Accessibility/*.swift Sources/LogTable/*.swift \
  Sources/EditContact/*.swift Sources/LogEntry/*.swift Sources/Rotor/*.swift Sources/Keyer/*.swift Sources/Lookup/*.swift Sources/Settings/*.swift Sources/BandPlan/*.swift Sources/LoTW/*.swift Sources/Export/*.swift Sources/Import/*.swift \
  Sources/Radio/*.swift Sources/Spots/*.swift Sources/Net/*.swift Sources/WSJTX/*.swift \
  tools/wsjtx-check/main.swift -o "$WORK/check"
"$WORK/check"
