#!/bin/bash
# Starts a COPY of the app as if this Mac had never run it. For trying the first start against a server.
#
#   EWS_CLIENT_KEY=<the key of the server> Scripts/first-launch-test.sh
#   EWS_SERVER=https://ews.example.com EWS_REPORT_INTERVAL=5 EWS_CLIENT_KEY=... Scripts/first-launch-test.sh
#   EWS_CLIENT_KEY=... Scripts/first-launch-test.sh -deviceName "Lab 1 PC 03"   # more flags go to the app
#
# What is new in the copy: its own bundle identifier (so empty settings and its own Keychain item),
# an empty folder for the files (so a new ID of the computer, no buffer, nothing registered).
# Your real settings, your real files and your real Keychain item are not touched.
# Quit the copy (menu bar item or Command-Q) and the script removes everything it made.
#
# The report interval comes from the server. Only set EWS_REPORT_INTERVAL to force it for this copy.
set -euo pipefail

cd "$(dirname "$0")/.."
APP=".build/EcoWattSense.app"
SERVER="${EWS_SERVER:-http://127.0.0.1:8000}"
: "${EWS_CLIENT_KEY:?Set EWS_CLIENT_KEY to the key of the server.}"
[ -d "$APP" ] || { echo "Build the app first: Scripts/build-app.sh" >&2; exit 1; }

ID="uk.co.ecowattsense.mac.firstrun.$(date +%s)"
WORK="$(mktemp -d)"
COPY="$WORK/EcoWattSense.app"
FILES="$WORK/files"
PID=""

# Removes only what this run made. The identifier always starts with the prefix above.
cleanup() {
    [ -n "$PID" ] && kill "$PID" 2>/dev/null || true
    case "$ID" in
        uk.co.ecowattsense.mac.firstrun.*)
            defaults delete "$ID" 2>/dev/null || true
            security delete-generic-password -s "$ID" -a server-key >/dev/null 2>&1 || true
            ;;
    esac
    rm -rf "$WORK"
    echo "Cleaned up: the copy, its files, its settings."
}
trap cleanup EXIT INT TERM

cp -R "$APP" "$COPY"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $ID" "$COPY/Contents/Info.plist"
codesign --force --sign - "$COPY" >/dev/null 2>&1

ARGUMENTS=(-sendReports YES -serverURL "$SERVER" -pingInterval 5 -filesFolder "$FILES" -showSettings YES -settingsPage server)
[ -n "${EWS_REPORT_INTERVAL:-}" ] && ARGUMENTS+=(-reportInterval "$EWS_REPORT_INTERVAL")

echo "First start of a copy ($ID), sending to $SERVER."
echo "Files of the copy: $FILES"
"$COPY/Contents/MacOS/EcoWattSense" "${ARGUMENTS[@]}" "$@" &
PID=$!
wait "$PID" || true
