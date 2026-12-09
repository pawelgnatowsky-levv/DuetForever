#!/usr/bin/env bash
# Builds the zip for WowUp/manual install and release.json (BigWigs packager format).
# Usage: scripts/build-release.sh  -> dist/DuetForever-<version>-forever.zip, dist/release.json, dist/notes.md
set -euo pipefail
cd "$(dirname "$0")/.."
TOC=DuetForever/DuetForever.toc
VERSION=$(sed -n 's/^## Version: *//p' "$TOC" | tr -d '\r')
INTERFACE=$(sed -n 's/^## Interface: *//p' "$TOC" | tr -d '\r' | cut -d, -f1)
[ -n "$VERSION" ] && [ -n "$INTERFACE" ] || { echo "Missing Version/Interface in $TOC" >&2; exit 1; }
ZIP="DuetForever-${VERSION}-forever.zip"
rm -rf dist && mkdir -p dist
zip -qr "dist/$ZIP" DuetForever -x '*.DS_Store'
cat > dist/release.json <<JSON
{
  "releases": [
    {
      "name": "DuetForever",
      "version": "${VERSION}",
      "filename": "${ZIP}",
      "nolib": false,
      "metadata": [
        { "flavor": "forever", "interface": ${INTERFACE} }
      ]
    }
  ]
}
JSON
# Release notes: this version's section from CHANGELOG.md
awk -v v="$VERSION" '/^## /{p = (index($0, "## " v " ") == 1 || $0 == "## " v)} p' DuetForever/CHANGELOG.md > dist/notes.md
[ -s dist/notes.md ] || echo "Duet Forever $VERSION" > dist/notes.md
echo "version=$VERSION"
echo "zip=dist/$ZIP"
