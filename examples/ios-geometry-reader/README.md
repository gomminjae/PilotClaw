# Verify SwiftUI geometry

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw -- run examples/ios-geometry-reader 8125
```

Open `http://127.0.0.1:8125/?app=ios&width=320&height=420`. Increment the child counter, resize the outer reader, and scroll the vertical viewport. The counter retains its value through resizing. It resets when the reader is unmounted and remounted.

The Playwright projects `ios-geometry-reader` and `ios-geometry-reader-export` check the interactive preview and standalone export in Google Chrome. The same Swift entry point builds against Apple's SwiftUI on iOS. Launch it with `--geometry-audit` to log the native measurements and exercise resizing, scrolling, and unmounting.

| Measurement | Native iPhone 18 Pro simulator | Chrome run and export |
| --- | --- | --- |
| Both axes unspecified | 10×10 | 10×10 |
| Vertical scroll reader | 240×10 | 240×10 |
| Horizontal scroll reader | 10×24 | 10×24 |
| Outer reader width and global x on resize | 140→180, x 106→66 | 140→180, x 106→66 |
| Nested 52×16 reader global x on resize | 113→73 | 113→73 |
| Vertical scroll reader global y after scrolling | 254→152 after scrolling to the end | 192→162 after a 30-point scroll |

The native root started 62 points below the simulator window origin. Its descendant local frames started at zero, as did the Chrome local frames. The Chrome check also passes a 6-point top inset through the preview environment and verifies the reader reports it. A native layout probe inside the reader received 120×70 for a fixed frame, 10×10 under `.fixedSize()`, and 160×10 in a vertical scroll view.

## PopupView coverage

Newdok resolves PopupView 4.1.19 at revision `ad7f6229e268aa4f45b2b27f60a030f89d8e7ab7`. Lines 90–144 of `Sources/PopupView/Utils.swift` were copied unchanged to a standalone compatibility target with `import UIKit` to expose the existing Dispatch queue shim. The target compiled for WASI in Swift 5 mode with strict-concurrency warnings for the getter closures' captures. The check covered both getter definitions and their view extensions.

- `FrameGetter` builds `GeometryReader { proxy -> AnyView in … }` in a background, compares the integral `CGRect` from `proxy.frame(in: .global)`, and assigns it through `Binding<CGRect>`.
- `SafeAreaGetter` uses the same background and builder shape, compares `proxy.safeAreaInsets` as `EdgeInsets`, and assigns it through `Binding<EdgeInsets>`.

The unchanged full `Utils.swift` check still reports missing `DispatchQueue` and `DispatchWorkItem` symbols. The isolated getters report actor-isolation errors in Swift 6 mode with the current shim. The unchanged Newdok `HomeExample` check from this branch stops at Xcode staging on native CFNetwork link declarations and bundled DesignSystem assets. The browser assertions exercise PilotClaw's geometry values directly. The PopupView audit covers the getter signatures at compile time.

The preview reader protocol and its content witness run on the main actor, where `Session` renders the view tree. This lets the witness access the actor-isolated `GeometryReader` when composed with `swiftui-main-actor-parity`. A focused Swift 6 WASI build with both SwiftOpenUI patches reproduced the conformance error at `378ea89` and compiled with the annotations. In the independent composition review, the scratch assembly with these annotations cleared both PopupView geometry getter errors in the unchanged `HomeExample` diagnostic.
