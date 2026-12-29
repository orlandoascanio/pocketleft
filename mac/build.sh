#!/bin/zsh
# Builds Pocket.app (Apple Silicon + Intel) and signs it with your Developer ID.
#
#   ./build.sh             build + sign            -> dist/Pocket.app
#   ./build.sh --release   also notarize + staple  -> dist/Pocket-<version>.dmg
#   ./build.sh --dmg-preview   builds + signs, then an unsigned dist/Pocket-preview.dmg to check the window
#
# --release needs NOTARY_PROFILE: the keychain profile you created with
#   xcrun notarytool store-credentials <name> --apple-id <you> --team-id VW98Z8698B
set -euo pipefail
cd "${0:A:h}"

VERSION=${VERSION:-1.8.7}
BUILD_NUMBER=${BUILD_NUMBER:-1}
IDENTITY=${IDENTITY:-"Developer ID Application: Manuel Cabeza (VW98Z8698B)"}
BUNDLE_ID=${BUNDLE_ID:-com.orlandoascanio.pocket.mac}
APP=dist/Pocket.app

echo "› Building"
swift build -c release --arch arm64 --arch x86_64
BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
BIN="$BIN_DIR/Pocket"

rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Pocket"
if [[ -d "$BIN_DIR/Pocket_Pocket.bundle" ]]; then
  cp -R "$BIN_DIR/Pocket_Pocket.bundle" "$APP/Contents/Resources/"
fi
if [[ -f "Sources/Pocket/Resources/pocket-mascot.png" ]]; then
  cp "Sources/Pocket/Resources/pocket-mascot.png" "$APP/Contents/Resources/"
fi
# Debug symbols so Sentry crash reports show function names (uploaded with --release).
dsymutil "$BIN" -o dist/Pocket.app.dSYM
iconutil -c icns AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Pocket</string>
  <key>CFBundleDisplayName</key><string>Pocket</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>Pocket</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.finance</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>Your money stays on your Mac.</string>
</dict>
</plist>
PLIST

echo "› Signing with $IDENTITY"
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"

# The disk image window: a background, fixed icon positions, no toolbar (layout in dmg/settings.py).
# dmgbuild writes the window layout itself, so no Finder scripting is needed.
make_dmg() {
  local venv=.build/dmgenv
  [[ -x $venv/bin/dmgbuild ]] || { python3 -m venv $venv && $venv/bin/pip install -q --disable-pip-version-check "dmgbuild==1.6.5"; }
  tiffutil -cathidpicheck dmg/background.png dmg/background@2x.png -out .build/dmg-background.tiff >/dev/null
  rm -f "$1"
  $venv/bin/dmgbuild -s dmg/settings.py -D app="$APP" -D background=.build/dmg-background.tiff "Pocket" "$1"
}

if [[ "${1:-}" == "--dmg-preview" ]]; then
  make_dmg dist/Pocket-preview.dmg
  echo "✓ dist/Pocket-preview.dmg (unsigned, for checking the window layout)"
  exit 0
fi

if [[ "${1:-}" != "--release" ]]; then
  echo "✓ Built $APP (signed, not notarized). Run with: open $APP"
  exit 0
fi

: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to your notarytool keychain profile name}"

echo "› Uploading debug symbols to Sentry"
if command -v sentry >/dev/null; then
  SENTRY_ORG=orlando-ascanio SENTRY_PROJECT=pocket-mac sentry debug-files upload dist/Pocket.app.dSYM --type dsym
else
  echo "! The sentry CLI isn't installed, so crash reports for $VERSION won't show function names."
  echo "  Install it (https://cli.sentry.dev), then run: SENTRY_ORG=orlando-ascanio SENTRY_PROJECT=pocket-mac sentry debug-files upload dist/Pocket.app.dSYM"
fi

echo "› Notarizing the app"
ditto -c -k --keepParent "$APP" dist/Pocket.zip
xcrun notarytool submit dist/Pocket.zip --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"

echo "› Making the disk image"
DMG="dist/Pocket-$VERSION.dmg"
make_dmg "$DMG"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"

echo "› Notarizing the disk image"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"

echo "› Checking with Gatekeeper"
spctl --assess --type execute --verbose "$APP"
spctl --assess --type open --context context:primary-signature --verbose "$DMG"
rm -f dist/Pocket.zip
echo "✓ $DMG is signed, notarized and stapled."
