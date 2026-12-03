#!/bin/bash
# Writes appcast.xml, the feed Solid Copy's updater reads
# (Sources/App/Updates.swift, Sparkle), for the release in build/release:
#
#   bash tools/make-appcast.sh release-notes-1.6.5.md [base URL]
#
# Run it after release.sh, once the release notes are written. It signs
# the update zip with the private key in your Keychain (Sparkle's
# sign_update; macOS may ask to let it use the key: allow it), and puts
# the notes in the feed, as HTML, for Sparkle's window. Publish
# appcast.xml and the update zip with the release, beside the download:
# Info.plist's SUFeedURL reads the latest release's appcast.xml.
#
# The base URL is where the update zip will be (default: the GitHub
# release for this version). For trying an update before publishing,
# give a local one (see Updates.swift).
set -euo pipefail
cd "$(dirname "$0")/.."
NOTES="${1:-}"
[ -f "$NOTES" ] || { echo "Usage: bash tools/make-appcast.sh <release notes .md> [base URL]" >&2; exit 2; }
OUT="build/release"
APP="$OUT/Solid Copy.app"
[ -d "$APP" ] || { echo "No release in $OUT: run release.sh first." >&2; exit 1; }
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")"
MINIMUM="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$APP/Contents/Info.plist")"
UPDATE="$OUT/Solid-Copy-$VERSION-$BUILD-update.zip"
[ -f "$UPDATE" ] || { echo "No update zip ($UPDATE): run release.sh again." >&2; exit 1; }
BASE="${2:-https://github.com/Scott-H5/solid-copy/releases/download/v$VERSION}"

SIGN="$(find build -path '*artifacts/sparkle/Sparkle/bin/sign_update' -type f | head -1)"
[ -n "$SIGN" ] || { echo "Sparkle's sign_update isn't here: run build.sh once to fetch Sparkle." >&2; exit 1; }
# sparkle:edSignature="..." length="..."
SIGNATURE="$("$SIGN" "$UPDATE")"
[[ "$SIGNATURE" == *edSignature=* ]] || { echo "Signing failed: $SIGNATURE" >&2; exit 1; }

# The notes as HTML, rendered by GitHub as the Read Me is. "]]>" would
# end the CDATA section early, so it's split.
BODY="$(gh api markdown -f mode=markdown -f text="$(cat "$NOTES")")"
[ -n "$BODY" ] || { echo "GitHub didn't render $NOTES. Is gh signed in (gh auth status)?" >&2; exit 1; }
BODY="${BODY//]]>/]]]]><![CDATA[>}"

cat > "$OUT/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Solid Copy</title>
    <item>
      <title>Solid Copy $VERSION</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MINIMUM</sparkle:minimumSystemVersion>
      <description><![CDATA[$BODY]]></description>
      <enclosure url="$BASE/$(basename "$UPDATE")" $SIGNATURE type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML
xmllint --noout "$OUT/appcast.xml"
echo "Wrote $(pwd)/$OUT/appcast.xml"
echo "Publish it with the release, with $(pwd)/$UPDATE"
