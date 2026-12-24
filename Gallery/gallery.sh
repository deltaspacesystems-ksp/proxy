#!/usr/bin/env bash
# Photographs every state of the interface in the iOS simulator into build/gallery/*.png.
set -euo pipefail
cd "$(dirname "$0")"
out="$PWD/../build/gallery"
mkdir -p "$out"
exec > >(tee "$out/log.txt") 2>&1
# The simulator sometimes hangs for good, so every step has a time limit in seconds.
limit() { echo "$(date +%T) ${*:2}" | cut -c1-160; perl -e 'alarm shift; exec @ARGV or die' "$@"; }

xcodegen generate --quiet
limit 600 xcodebuild -quiet -project Gallery.xcodeproj -scheme Gallery -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$out/dd" ARCHS=arm64 CODE_SIGNING_ALLOWED=NO build
limit 120 xcrun simctl list devices available
phone=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
phones = [d for os, l in json.load(sys.stdin)["devices"].items() if "iOS-27" in os for d in l if d["name"].startswith("iPhone")]
print(phones[0]["udid"])')
limit 120 xcrun simctl boot "$phone"
limit 420 xcrun simctl bootstatus "$phone"
limit 120 xcrun simctl install "$phone" "$out/dd/Build/Products/Debug-iphonesimulator/Gallery.app"
limit 30 xcrun simctl status_bar "$phone" override --time 9:41 --batteryState charged --batteryLevel 100 || true

shoot() { # <file name> <state>
  export SIMCTL_CHILD_STATE="$2"
  limit 60 xcrun simctl launch --terminate-running-process "$phone" app.proxy.gallery || return 0
  sleep 3
  limit 30 xcrun simctl io "$phone" screenshot "$out/$1.png" || true
}
limit 30 xcrun simctl ui "$phone" appearance light
shoot light-off off; sleep 10 # the first launch is slow, so this one is taken again below
for state in key pair code off off-used problem connecting listening heard working asking asking-silent job job-text history settings check shortcut; do shoot "light-$state" "$state"; done
limit 30 xcrun simctl ui "$phone" appearance dark
for state in key off-used listening working asking job settings; do shoot "dark-$state" "$state"; done
limit 30 xcrun simctl ui "$phone" content_size accessibility-large
for state in off asking settings; do shoot "large-$state" "$state"; done
