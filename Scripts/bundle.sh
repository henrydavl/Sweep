#!/bin/bash
# Assembles Sweep.app from the SwiftPM build. No Xcode project needed.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${CONFIG:-release}"
APP="$ROOT/build/Sweep.app"
BUNDLE_ID="com.henrydavidlie.sweep"
VERSION="0.1.0"

echo "Building ($CONFIG)…"
swift build -c "$CONFIG" --product SweepApp --package-path "$ROOT" >/dev/null
BIN="$(swift build -c "$CONFIG" --package-path "$ROOT" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/SweepApp" "$APP/Contents/MacOS/Sweep"

# The icon is drawn from vector code, so it is regenerated on every build rather
# than checked in as a binary blob.
echo "Drawing icon…"
ICONSET="$ROOT/build/Sweep.iconset"
rm -rf "$ICONSET"
swift "$ROOT/Scripts/MakeIcon.swift" "$ICONSET" >/dev/null
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/Sweep.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Sweep</string>
    <key>CFBundleDisplayName</key><string>Sweep</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleExecutable</key><string>Sweep</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>Sweep</string>
    <key>CFBundleIconName</key><string>Sweep</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSSupportsAutomaticTermination</key><true/>
</dict>
</plist>
PLIST

# TCC remembers Full Disk Access by bundle id *and* signing identity. Signing
# with a stable certificate means the grant survives rebuilds; ad-hoc signatures
# change on every build, so macOS treats each build as a new app and the user
# has to re-approve it every time.
# Order of preference: IDENTITY env var, a .signing-identity file in the repo
# root, a Developer ID certificate, then any Apple Development certificate.
IDENTITY="${IDENTITY:-}"
if [ -z "$IDENTITY" ] && [ -f "$ROOT/.signing-identity" ]; then
    IDENTITY="$(tr -d '\n' < "$ROOT/.signing-identity")"
fi
if [ -z "$IDENTITY" ]; then
    IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
        | grep -m1 "Developer ID Application" | sed -E 's/.*"(.*)"/\1/' || true)"
fi
if [ -z "$IDENTITY" ]; then
    IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
        | grep -m1 "Apple Development" | sed -E 's/.*"(.*)"/\1/' || true)"
fi
if [ -z "$IDENTITY" ]; then
    echo "No signing certificate found — using an ad-hoc signature."
    echo "Full Disk Access will need re-approving after every rebuild."
    IDENTITY="-"
fi

echo "Signing as: $IDENTITY"
codesign --force --deep --options runtime --sign "$IDENTITY" "$APP" 2>&1 | sed 's/^/  /'

echo
echo "Built $APP"
codesign -dv "$APP" 2>&1 | grep -E "Identifier|TeamIdentifier|Signature" | sed 's/^/  /' || true
