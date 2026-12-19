# SwiftUI scroll backing

PilotClaw mounts a `UIScrollView` for each SwiftUI `ScrollView` under the preview window's root view. Nested scroll views and UIKit representables mount in their nearest backed scroll view. Layout feedback supplies viewport frames and content sizes in points. Background, content, and overlay views are mounted in layout order, including zero-sized representables. A rerender retains the UIKit object at the same SwiftUI identity. Removing that identity detaches its view and discards its browser viewport.

Browser user scrolling and `setContentOffset(_:animated:)` share the UIKit scroll feedback path. `scrollViewDidScroll(_:)` runs when the effective bounds origin changes. A delegate can read the new `contentOffset` in that callback. `.scrollDisabled(_:)` applies through the SwiftUI environment. A separate UIKit `isScrollEnabled` setting survives toggling the SwiftUI modifier. A disabled viewport remains clipped and accepts programmatic offsets. Browser overflow supplies the scrolling behavior, so UIKit-specific bounce, indicators, and drag or deceleration delegate callbacks are outside this preview support.

## Run the fixture

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw -- run examples/ios-scroll-backing 8174
```

Open `http://127.0.0.1:8174/?app=ios` in Chrome and click **Inspect UIKit**. The initial outer viewport is 240 × 112 points with 240 × 260 points of content. The inner viewport is 216 × 48 points with 360 × 48 points of content. Scroll the inner view horizontally and the outer view vertically, then inspect again to read both UIKit offsets and the delegate flag. Expand the outer viewport, disable either scrolling layer, issue a programmatic jump or animation, shrink the content, and unmount and remount. The same Swift source builds against Apple SwiftUI and UIKit on iOS Simulator.

The browser tests start their own previews on ports 8174 and 8175.

```sh
npm --prefix tests/browser test -- --project=ios-scroll-backing --project=ios-scroll-backing-export
```

## SwiftUIIntrospect version selection

The external ScrollView fixture in `$TMPDIR/pilotclaw-introspect-platform.Y3xISa/runtime` exercises the upstream receiver selector. Its portable positive control supplies `iOSVersion(condition: { .current })` through the existing SPI. The standard `.iOS(.v15...)` predicate evaluates the built-in iOS version condition. That condition is `nil` on WASI, so the standard predicate creates no receiver to run the customization callback. On a qualifying iOS simulator both predicates can select a UIKit scroll view.

The review build uses the local UIKit lifecycle, GeometryReader feedback, WebKit scroll delegate, and ViewModifier checkpoints. The optional Introspect audit snapshot also uses the separately reviewed Objective-C associations, SwiftUI module exports, accessibility spelling, and actor isolation compatibility. The audit keeps the fixture and upstream sources byte-for-byte and compiles the guest for WASI.

On iOS 27.2 Simulator, both fixture customizations logged a `UIScrollView`. In Chrome 159, the WASI export rendered both scroll views and logged `PILOTCLAW_INTROSPECTION forced produced a real UIScrollView`. The built-in predicate remained inactive. The fixture emits each log on its first successful customization and updates its corresponding label.
