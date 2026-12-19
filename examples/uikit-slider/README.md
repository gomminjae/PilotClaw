# UIKit slider fixtures

The [UIKit app](SliderApp.swift) exercises default values, range changes and clamping, animated and immediate setters, disabled input, and continuous `UIAction` delivery. The [SwiftUI app](../ios-slider/SliderApp.swift) embeds a `UISlider` subclass with an inset track, custom colors, and separate normal and highlighted thumb images. Its binding receives one `.valueChanged` action when the user releases the thumb.

Both fixtures use the same Swift source on Apple UIKit and PilotClaw. Build each source as its own iOS application to run it in the simulator. For the SwiftUI app, add both files in [Resources](../ios-slider/Resources) to Copy Bundle Resources. The UIKit app uses scene-based launch.

With PilotClaw's development prerequisites installed, run these checks from the repository root.

```sh
npm ci --prefix tests/browser
npm --prefix tests/browser test -- \
  --project=uikit-slider --project=uikit-slider-export \
  --project=ios-slider --project=ios-slider-export
```

Playwright starts ordinary `pilotclaw run` and serves ordinary `pilotclaw export` output in Chrome. It checks the accessibility tree, keyboard changes, mouse capture, touch release and cancellation, action counts, and sampled canvas colors and thumb placement. The browser mapping uses one percent of the range per arrow key and jumps to the endpoints with Home and End. Programmatic animated changes honor the browser's reduced-motion preference.

Use `addAction(UIAction { ... }, for: .valueChanged)` for shared event handlers. Swift WASI currently lacks Objective-C runtime support for `#selector` and `@objc`. The custom thumb tests use supported `UIImage` resources. The fixtures cover the slider control itself and its SwiftUI bridge. [Selector fixture and compiler diagnostics](../uikit-target-action/README.md)
