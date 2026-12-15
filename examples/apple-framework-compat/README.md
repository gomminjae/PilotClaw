# Apple framework compatibility baseline

Each directory is a separate SwiftUI app. Its first view evaluates a framework API with fixed input, checks the result, and displays it as text. [PilotClaw issue #7](https://github.com/gomminjae/PilotClaw/issues/7)

## Results

| Fixture | API exercised | Apple SDK type-check | PilotClaw Wasm compile | PilotClaw first-screen mount |
| --- | --- | --- | --- | --- |
| [Foundation](foundation/FoundationApp.swift) | `Data.init(_:)` from UTF-8 bytes and `JSONDecoder.decode(_:from:)` into a `Decodable` struct | Pass, exit 0 | Pass | Pass, one render node displaying `Hello, Foundation` |
| [CoreGraphics](core-graphics/CoreGraphicsApp.swift) | `CGRect.init(x:y:width:height:)` and `CGRect.insetBy(dx:dy:)` | Pass, exit 0 | Fail at the import | Skipped after compile failure |
| [Combine](combine/CombineApp.swift) | `Just.init(_:)`, `Publisher.map(_:)`, and `Publisher.sink(receiveValue:)` | Pass, exit 0 | Fail at the import | Skipped after compile failure |

Foundation exited 0 with `passed: true`, `phase: "first-screen"`, `swiftFiles: 1`, and `initialRenderNodes: 1`. CoreGraphics and Combine each exited 1 with `passed: false` and `phase: "swift-build"`.

```text
core-graphics/CoreGraphicsApp.swift:1:8: error: no such module 'CoreGraphics'
combine/CombineApp.swift:1:8: error: no such module 'Combine'
```

## Next gap to implement

Support explicit `import CoreGraphics` for the rectangle geometry that the Wasm SDK already exposes through Foundation. The smallest reproducer is a Swift file containing this line.

```swift
import CoreGraphics
```

The one-line file passes Apple SDK type-checking and fails PilotClaw's `swift-build` phase with the same missing-module diagnostic. As a control, replacing only `import CoreGraphics` with `import Foundation` in the full fixture let it compile and mount one render node.

After adding module support, the one-line source should compile. The original CoreGraphics app should pass `compat --json` at `first-screen` with one render node. Insetting a 100 × 40 rectangle at (0, 0) by (10, 5) should yield an 80 × 30 rectangle at (10, 5) and display `Inset size: 80 × 30`.

## Reproduce

Run from the repository root. The Apple check uses Xcode 27.2 (27B52), Apple Swift 6.4.2, and the iOS 27.2 simulator SDK targeting arm64 iOS 14.0.

```sh
(
  sdk=$(xcrun --sdk iphonesimulator --show-sdk-path) || exit $?
  for fixture in examples/apple-framework-compat/*/*.swift; do
    xcrun --sdk iphonesimulator swiftc -typecheck -parse-as-library \
      -target arm64-apple-ios14.0-simulator -sdk "$sdk" "$fixture" || exit $?
  done
)
```

The PilotClaw check uses Swift.org 6.4.3 with the `swift-6.4.3-RELEASE_wasm` SDK, Rust 1.93.1 with the `wasm32-wasip1` target, and Node.js 22.22.3. The CLI builds each app and probes the first screen under Node WASI.

```sh
(
  export PATH="$HOME/Library/Developer/Toolchains/swift-6.4.3-RELEASE.xctoolchain/usr/bin:$PATH"
  cargo build --locked --manifest-path engine/Cargo.toml --bin pilotclaw || exit $?
  for framework in foundation core-graphics combine; do
    compat_exit=0
    engine/target/debug/pilotclaw compat "examples/apple-framework-compat/$framework" --json || compat_exit=$?
    printf '%s exit status: %s\n' "$framework" "$compat_exit"
  done
)
```
