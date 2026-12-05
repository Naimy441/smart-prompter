#!/bin/zsh
# Builds a Developer ID–signed, notarized, stapled DMG in ./build.
#   NOTARY_PROFILE=<keychain profile> ./release.sh
# Create the profile once with: xcrun notarytool store-credentials <name>
set -e
cd "$(dirname "$0")"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
IDENTITY=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | grep -m1 "Developer ID Application" | sed -E 's/.*"(.*)"/\1/')}
[[ -n "$IDENTITY" ]] || { echo "No Developer ID Application certificate found."; exit 1; }

swift build -c release --arch arm64 --arch x86_64
BIN=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)
APP="build/Smart Prompter.app"
DMG="build/SmartPrompter-$VERSION.dmg"
rm -rf "$APP" "$DMG" build/dmg
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/SmartPrompter" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"

echo "Signing with: $IDENTITY"
codesign --force --options runtime --timestamp --entitlements Resources/SmartPrompter.entitlements --sign "$IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"

mkdir -p build/dmg
cp -R "$APP" build/dmg/
ln -s /Applications build/dmg/Applications
hdiutil create -volname "Smart Prompter" -srcfolder build/dmg -ov -format UDZO "$DMG" >/dev/null
codesign --force --timestamp --sign "$IDENTITY" "$DMG"
rm -rf build/dmg

if [[ -n "$NOTARY_PROFILE" ]]; then
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
  spctl --assess --type open --context context:primary-signature --verbose "$DMG"
else
  echo "NOTARY_PROFILE not set: signed but not notarized."
fi
echo "Done: $DMG"
