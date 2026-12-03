#!/bin/bash
# Signs a built Solid Copy with a Developer ID, inside out, as Sparkle
# (the updater, Sources/App/Updates.swift) needs:
#
#   bash tools/sign-app.sh <path to the .app> "<signing identity>" [--timestamp]
#
# Used by build.sh install (no timestamp: quicker, and fine on this Mac)
# and release.sh (--timestamp, which Apple's notarizing needs).
#
# Why inside out, and not codesign --deep: Sparkle's helpers (its
# installer, downloader, Autoupdate and Updater.app) come from Sparkle
# signed "ad hoc", with no developer, so each is signed with yours, with
# the hardened runtime and no entitlements of Solid Copy's: the installer
# must not be sandboxed, or it couldn't replace the app. (--deep would
# give every one of them the app's sandbox.) Then Sparkle's framework,
# then the app last, so its signature covers theirs. The app keeps the
# entitlements Xcode signed it with, with the bundle ID filled in (the
# file in macOS/ has it as a placeholder).
set -euo pipefail
APP="$1"
IDENTITY="$2"
STAMP="${3:---timestamp=none}"

ENTITLEMENTS="$(mktemp)"
trap 'rm -f "$ENTITLEMENTS"' EXIT
codesign -d --entitlements - --xml "$APP" > "$ENTITLEMENTS" 2>/dev/null
[ -s "$ENTITLEMENTS" ] || { echo "Couldn't read the app's entitlements from $APP." >&2; exit 1; }

sign() { codesign --force --options runtime "$STAMP" --sign "$IDENTITY" "$@"; }

SPARKLE="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
if [ -d "$SPARKLE" ]; then
  sign "$SPARKLE/XPCServices/Installer.xpc"
  # The downloader keeps its own entitlements (it fetches the update).
  sign --preserve-metadata=entitlements "$SPARKLE/XPCServices/Downloader.xpc"
  sign "$SPARKLE/Autoupdate"
  sign "$SPARKLE/Updater.app"
  sign "$APP/Contents/Frameworks/Sparkle.framework"
fi
sign --entitlements "$ENTITLEMENTS" "$APP"
codesign --verify --deep --strict "$APP"
