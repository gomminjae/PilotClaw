# SwiftUI safe areas

Run the fixture from the repository root with the [preview toolchain](../../README.md).

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw -- run examples/ios-safe-area 8134
```

Open [the asymmetric 320 × 420 preview](http://127.0.0.1:8134/?app=ios&width=320&height=420&safeArea=24,13,31,19). The blue background uses `edgesIgnoringSafeArea(.all)`. The red content reaches the top and trailing edges. **Show insets** demonstrates a top inset with default spacing, a leading inset with negative fractional spacing, and a bottom inset with an independent tap gesture. **Show cover** presents a full-screen cover and removes the underlying gesture target until dismissal.

The `safeArea` query parameter supplies the preview container's insets in top, leading, bottom, trailing order, in logical points. Both the regular preview and the exported entry point accept it. The ordinary browser host defaults to zero system insets at every canvas size. It has no native status bar, device cutout, or keyboard occlusion feed. The engine accepts separate host-provided container and keyboard bands and combines overlapping bands by their larger extent. A preview with zero keyboard occlusion keeps the container region when `.keyboard` is ignored. GeometryReader reports the region at its placed boundary. The explicit `EnvironmentValues.safeAreaInsets` override takes precedence.

## Native reference measurements

A SwiftUI probe ran in a UIKit `UIHostingController` on the iOS 27.2 iPhone 18 Pro simulator. The 402 × 874-point host reported insets of top 73, leading 17, bottom 53, trailing 23 after UIKit applied additional safe-area insets of 11, 17, 19, and 23. Frames below use `x, y, width, height` in logical points.

| Probe | Measured result |
| --- | --- |
| Unmodified flexible root | Content was `17, 73, 362, 748`. |
| Legacy alias and selected edges | The legacy background covered `0, 0, 402, 874`. Selecting top and trailing gave the child `17, 0, 385, 821`. The wrapper reported 362 × 748. |
| Nested fixed frame and padding | A top-aligned 50-point frame offered its flexible child 402 × 123 after ignoring the reached edges. Center alignment offered 402 × 50. A centered 100 × 50 fixed child stayed at `148, 422, 100, 50`. Padding by 15 moved all four edges inward and kept the child at `32, 88, 332, 718`. |
| Bottom inset | For height 30 and spacing 7, the inset received a 362 × 741 proposal and its sibling received 362 × 711. The sibling's reported bottom inset grew from 53 to 90. Omitting spacing reserved 8 points on both tested axes. |
| Inset order and alignment | Two bottom insets reserved the outer 23 points first and the inner 37 points second. Leading and trailing alignment placed the bars at `17, 801, 110, 20` and `289, 768, 90, 30`. A leading inset with spacing −7 reserved 23 points for a 30-point bar. |
| Region selection | With zero keyboard occlusion, ignoring `.keyboard` left the root at `17, 73, 362, 748`, and ignoring `.container` expanded it. The simulator probe had an active text field with a hardware keyboard. The engine test separately supplies a nonzero keyboard band to check region selection. |

The focused PopupView 4.1.19 check used Newdok's unchanged `PopupBackgroundView.swift` with a small driver, its two helper functions, its dismissal enum, and a Foundation `UUID` alias. The file type-checked against the native iOS SDK and built for WASI. Its first-screen check stopped at the outer `AnimatedView` created by `.animation(_:value:)`. The safe-area fixture renders and exercises the legacy modifier directly.

The Chrome smoke test checks colored pixels, measured frames and insets, and gesture isolation in both `run` and `export`. It uses the installed Chrome with WebGPU through the repository's Playwright configuration.

```sh
npm test --prefix tests/browser -- --project ios-safe-area --project ios-safe-area-export
```
