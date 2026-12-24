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
killall XCBBuildService SourceKitService 2> /dev/null || true # the machine has little memory
# A freshly started phone keeps the machine busy for minutes, and everything done meanwhile times out.
for wait in $(seq 60); do [ "$(sysctl -n vm.loadavg | cut -d' ' -f2 | cut -d. -f1)" -lt 15 ] && break; sleep 10; done
uptime
install() { limit 300 xcrun simctl install "$phone" "$out/dd/Build/Products/Debug-iphonesimulator/Gallery.app"; }
install || install
limit 30 xcrun simctl status_bar "$phone" override --time 9:41 --batteryState charged --batteryLevel 100 || true

export SIMCTL_CHILD_STATE_FILE="$out/state"

app() { ps -Ao pid=,rss=,%cpu=,comm= | grep '/Gallery$' | head -1 | cut -c1-40; }
# A view that lays itself out forever eats all memory and freezes the whole machine, so it is stopped early.
while sleep 1; do
  read -r pid memory _ <<< "$(app)" || true
  if [ "${memory:-0}" -gt 1500000 ]; then
    echo "MEMORY $(app) in $(cat "$out/state")"
    sample "$pid" 1 -file "$out/memory-$(cat "$out/state").txt" > /dev/null 2>&1 || true
    kill -9 "$pid"
  fi
done &
watchdog=$!
trap 'kill $watchdog' EXIT

start() {
  printf text > "$out/state"
  for try in 1 2 3; do uptime; limit 300 xcrun simctl launch --terminate-running-process "$phone" app.proxy.gallery && return 0; done
}
shown() { [ "$(cat "$out/state.shown" 2> /dev/null)" = "$1" ]; }
shoot() { # <file name> <state>
  printf %s "$2" > "$out/state"
  for wait in $(seq 40); do shown "$2" && break; sleep 1; done
  echo "$(date +%T) $1 $(app)"
  if ! shown "$2"; then
    echo "$1 DID NOT APPEAR"
    read -r pid _ <<< "$(app)" || true
    [ -z "$pid" ] || limit 60 sample "$pid" 2 -file "$out/stuck-$1.txt" > /dev/null || true
    [ -z "$pid" ] || kill -9 "$pid" || true
    start; return 0
  fi
  sleep 2
  limit 60 xcrun simctl io "$phone" screenshot "$out/$1.png" > /dev/null || true
}
send() { (cd "$out" && zip -q ../gallery.zip *.txt *.png && limit 120 gh release upload gallery ../gallery.zip --clobber) || true; }

limit 60 xcrun simctl ui "$phone" appearance light
start
for state in claude connect off-used working asking; do shoot "light-$state" "$state"; done; send
for state in job settings history shortcut; do shoot "light-$state" "$state"; done; send
limit 60 xcrun simctl ui "$phone" appearance dark
for state in off-used working settings job; do shoot "dark-$state" "$state"; done; send
limit 60 xcrun simctl ui "$phone" content_size accessibility-large
for state in off asking settings; do shoot "large-$state" "$state"; done; send
limit 60 xcrun simctl ui "$phone" content_size large
limit 60 xcrun simctl ui "$phone" appearance light
for state in pair code off problem listening connecting heard asking-silent job-text check; do shoot "light-$state" "$state"; done
