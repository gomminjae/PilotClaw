#!/bin/sh
set -eu

cd "$(dirname "$0")"

sdk=swift-6.4.3-RELEASE_wasm
PILOTCLAW_SWIFTOPENUI_PATH=$(python3 ../../scripts/prepare_swift_open_ui.py)
export PILOTCLAW_SWIFTOPENUI_PATH
layout_target="$PWD/.build/layout"
cargo build --locked --manifest-path ../../engine/Cargo.toml --package pilotclaw-layout \
    --target wasm32-wasip1 --release --target-dir "$layout_target"
swift build --swift-sdk "$sdk" --configuration release -Xswiftc -Osize -Xlinker --strip-all \
    -Xlinker "$layout_target/wasm32-wasip1/release/libpilotclaw_layout.a"
build_dir=$(swift build --swift-sdk "$sdk" --configuration release --show-bin-path)
npm ci --ignore-scripts --no-audit --no-fund

preview_dir=../../web/pkg/swift-counter
mkdir -p "$preview_dir/wasi"
cp "$build_dir/SwiftCounter.wasm" "$preview_dir/Counter.wasm"
cp -R node_modules/@bjorn3/browser_wasi_shim/dist/. "$preview_dir/wasi/"
