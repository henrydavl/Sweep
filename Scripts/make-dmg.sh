#!/bin/bash
# Builds Sweep.app and packages it as a distributable disk image.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${VERSION:-$(grep -m1 'VERSION=' "$ROOT/Scripts/bundle.sh" | sed -E 's/.*"(.*)"/\1/')}"
DIST="$ROOT/dist"
STAGE="$ROOT/build/dmg-stage"
DMG="$DIST/Sweep-$VERSION.dmg"

"$ROOT/Scripts/bundle.sh"

echo
echo "Packaging $DMG…"
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE" "$DIST"
cp -R "$ROOT/build/Sweep.app" "$STAGE/"
# The Applications symlink is what makes the window a drag-to-install target.
ln -s /Applications "$STAGE/Applications"

hdiutil create \
    -volname "Sweep $VERSION" \
    -srcfolder "$STAGE" \
    -ov -format UDZO \
    "$DMG" >/dev/null

rm -rf "$STAGE"

# Sign the image too, so its contents cannot be swapped after the fact.
IDENTITY="${IDENTITY:-}"
if [ -z "$IDENTITY" ] && [ -f "$ROOT/.signing-identity" ]; then
    IDENTITY="$(tr -d '\n' < "$ROOT/.signing-identity")"
fi
if [ -n "$IDENTITY" ]; then
    codesign --force --sign "$IDENTITY" "$DMG" && echo "Signed the disk image."
fi

echo
echo "Built $DMG"
echo "  size: $(du -h "$DMG" | cut -f1)"
shasum -a 256 "$DMG" | sed 's/^/  sha256: /'
