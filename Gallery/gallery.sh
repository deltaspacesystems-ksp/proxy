#!/usr/bin/env bash
# Photographs every state of the interface in the iOS simulator into build/gallery/*.png.
set -euo pipefail
cd "$(dirname "$0")"
out="$PWD/../build/gallery"
mkdir -p "$out"
xcodegen generate --quiet
phone=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
phones = [d for os, l in json.load(sys.stdin)["devices"].items() if "iOS-27" in os for d in l if d["name"].startswith("iPhone")]
print(phones[0]["udid"])')
xcrun simctl boot "$phone"
xcodebuild -quiet -project Gallery.xcodeproj -scheme Gallery -destination "id=$phone" -derivedDataPath "$out/dd" CODE_SIGNING_ALLOWED=NO build
xcrun simctl bootstatus "$phone" -b > /dev/null
xcrun simctl install "$phone" "$out/dd/Build/Products/Debug-iphonesimulator/Gallery.app"
xcrun simctl status_bar "$phone" override --time 9:41 --batteryState charged --batteryLevel 100

shoot() { # <file name> <state>
  SIMCTL_CHILD_STATE="$2" xcrun simctl launch --terminate-running-process "$phone" app.proxy.gallery > /dev/null
  sleep 3
  xcrun simctl io "$phone" screenshot "$out/$1.png" 2> /dev/null
}
xcrun simctl ui "$phone" appearance light
SIMCTL_CHILD_STATE=off xcrun simctl launch "$phone" app.proxy.gallery > /dev/null; sleep 12 # the first launch is slow
for state in key pair code off problem connecting listening heard working asking job; do shoot "light-$state" "$state"; done
xcrun simctl ui "$phone" appearance dark
for state in off listening asking job; do shoot "dark-$state" "$state"; done
xcrun simctl ui "$phone" content_size accessibility-large
for state in off asking; do shoot "large-$state" "$state"; done
