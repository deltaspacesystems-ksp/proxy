#!/usr/bin/env bash
# Builds build/Proxy.ipa (unsigned) on macOS with Xcode 27. LiveContainer or SideStore signs it on the phone.
set -euo pipefail
cd "$(dirname "$0")"
skydive=10456012c84261a648005dc594c07bde4c5a5370
tailscale=6e39932dde8ba75d13a79281cb0792d78e74e79f
mkdir -p build

swiftc App/ComputerAction.swift App/WakeWord.swift App/Links.swift App/HTTP.swift Tests/main.swift -o build/check
build/check
swiftc -swift-version 6 App/Links.swift App/HTTP.swift App/Tools.swift App/Server.swift Tests/Server/main.swift -o build/server
build/server & node Tests/connector.mjs; kill $!

if [ ! -d vendor/skydive ]; then
  git clone --quiet https://github.com/JuanQuenga/skydive-ios.git vendor/skydive
  git -C vendor/skydive checkout --quiet --detach "$skydive"
fi
[ "$(git -C vendor/skydive rev-parse HEAD)" = "$skydive" ] || { echo "vendor/skydive is not at $skydive" >&2; exit 1; }
(
  cd vendor/skydive
  python3 Scripts/bootstrap.py
  export RUSTUP_TOOLCHAIN=1.95.0
  rustup toolchain install "$RUSTUP_TOOLCHAIN" --profile minimal
  rustup target add --toolchain "$RUSTUP_TOOLCHAIN" aarch64-apple-ios aarch64-apple-ios-sim
  bash Scripts/build-glide-pairing.sh
)

if [ ! -d vendor/libtailscale ]; then
  git clone --quiet https://github.com/tailscale/libtailscale.git vendor/libtailscale
  git -C vendor/libtailscale checkout --quiet --detach "$tailscale"
fi
[ "$(git -C vendor/libtailscale rev-parse HEAD)" = "$tailscale" ] || { echo "vendor/libtailscale is not at $tailscale" >&2; exit 1; }
(
  cd vendor/libtailscale
  make c-archive-ios
  # Every Go module inside asks for its licence to come along.
  GOOS=ios GOARCH=arm64 CGO_ENABLED=1 go list -deps -tags ios -f '{{with .Module}}{{.Path}} {{.Dir}}{{end}}' . | sort -u | while read -r name folder; do
    printf '\n===== %s\n\n' "$name"
    cat "$folder"/LICENSE* "$folder"/COPYING* 2> /dev/null || true
  done > ../../build/Tailscale-licenses.txt
)

xcodegen generate
xcodebuild -project Proxy.xcodeproj -scheme Proxy -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath build/DerivedData -skipMacroValidation CODE_SIGNING_ALLOWED=NO build
rm -rf build/Payload build/Proxy.ipa
mkdir build/Payload
cp -R build/DerivedData/Build/Products/Release-iphoneos/Proxy.app build/Payload/
(cd build && zip -qry Proxy.ipa Payload)
echo "build/Proxy.ipa"
