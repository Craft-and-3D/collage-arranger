#!/bin/zsh
# Build CollageArranger.app ("Collage Arranger") and install it to ~/Applications.
#
#   ./build.sh                 build, sign, install to ~/Applications
#   BUILD_ONLY=1 ./build.sh    build and sign into build/ only (used by CI)
#   NOTARIZE=1 ./build.sh      also notarize, staple and write dist/CollageArranger-<version>.zip
#
# Signing: uses your "Developer ID Application" certificate if one is in the
# keychain (or SIGN_ID="Developer ID Application: Name (TEAMID)"), otherwise signs
# ad hoc, which only runs on this Mac. Notarizing needs a notarytool keychain
# profile, created once with:
#   xcrun notarytool store-credentials OpenWithPopup --apple-id you@example.com --team-id TEAMID
# One profile serves every app signed by the same team; the default is the maintainer's,
# shared with ChooseWith (named before its rename). Override it with NOTARY_PROFILE=...
set -euo pipefail
cd "${0:A:h}"

APP=build/CollageArranger.app
DEST="$HOME/Applications/CollageArranger.app"
NOTARY_PROFILE="${NOTARY_PROFILE:-OpenWithPopup}"
SOURCES=(Sources/**/*.swift)

if [[ -z "${SIGN_ID:-}" && -z "${CI:-}" ]]; then
  SIGN_ID=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -1)
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
# What both apps share: the arrangements, and the fonts with their licenses.
cp -R ../layouts.json ../fonts.json ../fonts "$APP/Contents/Resources/"
# The app icon (an Icon Composer file) and the accent color, compiled by actool.
if [[ -d Resources/AppIcon.icon ]]; then
  # Absolute paths: actool's helper can resolve relative ones against another folder.
  xcrun actool "$PWD/Resources/AppIcon.icon" "$PWD/Resources/Assets.xcassets" --compile "$PWD/$APP/Contents/Resources" --platform macosx \
    --minimum-deployment-target 14.0 --app-icon AppIcon --accent-color AccentColor \
    --output-partial-info-plist "$PWD/build/icon-partial.plist" >/dev/null
fi
swiftc -O -swift-version 5 -target arm64-apple-macos14 -o build/collage-arm64 "${SOURCES[@]}"
swiftc -O -swift-version 5 -target x86_64-apple-macos14 -o build/collage-x86_64 "${SOURCES[@]}"
lipo -create build/collage-arm64 build/collage-x86_64 -output "$APP/Contents/MacOS/CollageArranger"

if [[ -n "${SIGN_ID:-}" ]]; then
  echo "Signing with: $SIGN_ID"
  codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
else
  echo "No Developer ID certificate; signing ad hoc (runs on this Mac only)."
  codesign --force --sign - "$APP"
fi
codesign --verify --strict "$APP"

if [[ "${NOTARIZE:-0}" == 1 ]]; then
  [[ -n "${SIGN_ID:-}" ]] || { echo "Notarizing needs a Developer ID certificate."; exit 1; }
  mkdir -p dist
  ditto -c -k --keepParent "$APP" build/notarize.zip
  xcrun notarytool submit build/notarize.zip --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  spctl --assess --type execute --verbose "$APP"
  VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Info.plist)
  ZIP="dist/CollageArranger-$VERSION.zip"
  rm -f "$ZIP"
  ditto -c -k --keepParent "$APP" "$ZIP"
  echo "Release: $ZIP"
  echo "SHA-256: $(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
fi

if [[ "${BUILD_ONLY:-0}" == 1 ]]; then
  echo "Built $APP"
  exit 0
fi

pkill -x CollageArranger || true
mkdir -p "$HOME/Applications"
rm -rf "$DEST"
cp -R "$APP" "$DEST"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST"
echo "Installed $DEST"
