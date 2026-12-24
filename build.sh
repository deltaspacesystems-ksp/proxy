#!/usr/bin/env bash
# Builds build/Proxy.ipa (unsigned) on macOS with Xcode 27. LiveContainer or SideStore signs it on the phone.
set -euo pipefail
cd "$(dirname "$0")"
skydive=10456012c84261a648005dc594c07bde4c5a5370
mkdir -p build

swiftc App/ComputerAction.swift App/WakeWord.swift App/Reply.swift Tests/main.swift -o build/check
build/check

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

xcodegen generate
xcodebuild -project Proxy.xcodeproj -scheme Proxy -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath build/DerivedData -skipMacroValidation CODE_SIGNING_ALLOWED=NO build
rm -rf build/Payload build/Proxy.ipa
mkdir build/Payload
cp -R build/DerivedData/Build/Products/Release-iphoneos/Proxy.app build/Payload/
(cd build && zip -qry Proxy.ipa Payload)
echo "build/Proxy.ipa"
