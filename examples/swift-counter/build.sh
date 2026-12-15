#!/bin/sh
set -eu

cd "$(dirname "$0")"

sdk=swift-6.4.3-RELEASE_wasm
swift build --swift-sdk "$sdk" --configuration release -Xswiftc -Osize -Xlinker --strip-all
build_dir=$(swift build --swift-sdk "$sdk" --configuration release --show-bin-path)
npm ci --ignore-scripts --no-audit --no-fund

preview_dir=../../web/pkg/swift-counter
mkdir -p "$preview_dir/wasi"
cp "$build_dir/SwiftCounter.wasm" "$preview_dir/Counter.wasm"
cp -R node_modules/@bjorn3/browser_wasi_shim/dist/. "$preview_dir/wasi/"
