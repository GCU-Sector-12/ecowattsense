#!/bin/bash
# Builds .build/EcoWattSense.app from the Swift package.
# Ad hoc signed: runs on the Mac that built it. A copy for other people needs
# Developer ID signing and notarisation (paid Apple Developer account).
set -euo pipefail

cd "$(dirname "$0")/.."
swift build -c release --product EcoWattSenseApp

APP=".build/EcoWattSense.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp ".build/release/EcoWattSenseApp" "$APP/Contents/MacOS/EcoWattSense"
cp AppBundle/Info.plist "$APP/Contents/Info.plist"
# The Dock icon. Made by Scripts/make-icon.swift.
mkdir -p "$APP/Contents/Resources"
cp AppBundle/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"

echo "Built $APP"
