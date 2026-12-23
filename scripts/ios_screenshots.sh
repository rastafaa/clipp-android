#!/bin/bash
set -euo pipefail

# Screenshots of a Debug simulator build with sample data.
# Usage: ios_screenshots.sh <Clipp.app> <output dir> <simulator name>...

APP="$1"; OUT="$2"; shift 2
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")"
mkdir -p "$OUT"

# iPhone Duo has two displays, and simctl insists on being told which one. It
# lists them in its error. The one that is off (the inner one when folded, the
# outer one when open) comes out black.
capture() { # <udid> <path without extension>
    local log display
    if log="$(xcrun simctl io "$1" screenshot "$2.png" 2>&1)"; then return; fi
    local displays; displays="$(grep -oE -- '--display=[0-9]+' <<< "$log" || true)"
    if [[ -z "$displays" ]]; then echo "$log" >&2; return 1; fi
    for display in $displays; do
        xcrun simctl io "$1" screenshot "$display" "$2-display${display#*=}.png"
    done
}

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
    for mode in ClippDemo ClippDemoImage ClippDemoSideways ClippDemoWidget ClippDemoKeyboard; do
        xcrun simctl launch --terminate-running-process "$udid" "$BUNDLE_ID" "-$mode"
        sleep 8
        capture "$udid" "$OUT/$name-$mode"
    done
    xcrun simctl shutdown "$udid"
done
