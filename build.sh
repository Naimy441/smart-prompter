#!/bin/zsh
# Builds "Smart Prompter.app" into ./build
set -e
cd "$(dirname "$0")"
swift build -c release
APP="build/Smart Prompter.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/SmartPrompter "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"
