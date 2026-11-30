#!/bin/bash
# Builds the app and copies it to ~/Applications (no sudo). "Start at login" needs the app
# to stay in one place, and the build folder is not a good place for that.
#
#     Scripts/install-app.sh
set -euo pipefail

cd "$(dirname "$0")/.."
Scripts/build-app.sh

target="$HOME/Applications"
mkdir -p "$target"
rm -rf "$target/EcoWattSense.app"
cp -R .build/EcoWattSense.app "$target/EcoWattSense.app"
echo "Installed $target/EcoWattSense.app"
