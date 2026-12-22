#!/bin/bash
set -euo pipefail

# Screenshots of a Debug simulator build with sample data.
# Usage: ios_screenshots.sh <Clipp.app> <output dir> <simulator name>...

APP="$1"; OUT="$2"; shift 2
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")"
mkdir -p "$OUT"

for device in "$@"; do
    udid="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
found = [d["udid"] for ds in json.load(sys.stdin)["devices"].values() for d in ds if d["name"] == sys.argv[1]]
print(found[-1] if found else "")' "$device")"
    if [[ -z "$udid" ]]; then
        echo "[!] No simulator named '$device'" >&2
        exit 1
    fi
    echo "[*] $device ($udid)"
    xcrun simctl bootstatus "$udid" -b > /dev/null
    xcrun simctl install "$udid" "$APP"
    name="${device// /-}"
    for mode in ClippDemo ClippDemoImage ClippDemoWidget; do
        xcrun simctl launch --terminate-running-process "$udid" "$BUNDLE_ID" "-$mode"
        sleep 8
        xcrun simctl io "$udid" screenshot "$OUT/$name-$mode.png"
    done
    xcrun simctl shutdown "$udid"
done
