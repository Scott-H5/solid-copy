#!/bin/bash
# Checks SHA256.swift against the published test vectors and CryptoKit
# (tools/sha256-check). Writes nothing outside a temporary folder.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
xcrun swiftc -swift-version 5 Sources/Model/SHA256.swift tools/sha256-check/main.swift -o "$WORK/check"
"$WORK/check"
