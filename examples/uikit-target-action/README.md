# UIKit target–action on Wasm

The programmatic [`UIButton` selector fixture](selector/SelectorApp.swift) type-checks against Apple UIKit. It fails during the Swift Wasm build because Objective-C interoperability is unavailable. The matching [`UIAction` fixture](ui-action/ActionApp.swift) listens for the same `.touchUpInside` event and updates the tap count on the button in the browser. [PilotClaw issue #6](https://github.com/gomminjae/PilotClaw/issues/6)

## Reproduce the builds

Run these commands from the repository root. The Apple check used Xcode 27.2 (27B52), Apple Swift 6.4.2, and the iOS 27.2 simulator SDK with an iOS 14.0 deployment target. Both files passed type-checking independently.

```sh
(
  sdk=$(xcrun --sdk iphonesimulator --show-sdk-path) || exit $?
  for fixture in selector/SelectorApp.swift ui-action/ActionApp.swift; do
    xcrun --sdk iphonesimulator swiftc -typecheck -parse-as-library \
      -target arm64-apple-ios14.0-simulator -sdk "$sdk" \
      "examples/uikit-target-action/$fixture" || exit $?
  done
)
```

Use Swift.org 6.4.3 and `swift-6.4.3-RELEASE_wasm`, as described in the [repository setup](../../README.md#run-an-ios-preview). This command builds the fixture against PilotClaw's UIKit compatibility module.

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw -- \
  compat examples/uikit-target-action/selector --json
```

The selector build exits with status 1 and reports `passed: false` at phase `swift-build`. The compiler emits three distinct diagnostics in `SelectorApp.swift`.

```text
error: Objective-C interoperability is disabled
error: '#selector' can only be used with the Objective-C runtime
error: cannot find type 'UIEvent' in scope
```

The compiler reports the first two errors for all three handler forms. The `UIEvent` diagnostic comes from the sender-and-event handler. PilotClaw's `UIControl` implements closure registration and dispatch through `addAction(_:for:)` and `sendActions(for:)`. It has no selector registry or `addTarget` API.

## Run the `UIAction` migration

The original `@objc countTap(_:)` takes the button as its sender. Keep the body as a plain Swift method and read the originating button from `UIAction.sender` inside the closure. The weak capture avoids retaining the target through its own button.

```swift
button.addAction(UIAction { [weak self] action in
    guard let sender = action.sender as? UIButton else { return }
    self?.countTap(sender)
}, for: .touchUpInside)
```

With the repository's browser prerequisites, including `wasm-bindgen` 0.2.130, run the migrated app.

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw -- \
  run examples/uikit-target-action/ui-action 8005
```

Open <http://127.0.0.1:8005/?app=ios> in a WebGPU-enabled browser. Click **Taps: 0** and then **Taps: 1**. The button should show **Taps: 2** after the second click.

The Wasm build and initial render passed with two render nodes. In Chrome, the rendered button advanced from **Taps: 0** to **Taps: 1** to **Taps: 2**, verifying sender delivery and retained Swift state across browser clicks.

## Handler signatures and follow-up limits

| Selector handler in the fixture | Apple SDK type-check | Swift 6.4.3 Wasm | `UIAction` migration |
| --- | --- | --- | --- |
| `() -> Void` | Pass | Compile error | Ignore the closure argument and call the method. |
| `(UIButton) -> Void` | Pass | Compile error | Cast `action.sender` to `UIButton` during dispatch. |
| `(UIButton, UIEvent?) -> Void` | Pass | Compile error | The preview supplies the sender only. Handlers that use the event need a separate input model. |

The closure signature is `(UIAction) -> Void`. A browser tap dispatches `.touchUpInside` and `.primaryActionTriggered` for supported buttons. The preview has no `UIEvent` payload, selector lookup, `nil`-target responder-chain resolution, or selector removal and introspection. A follow-up that preserves `#selector` syntax would need toolchain support or a source transformation before this compiler stage. Only Apple SDK type-checking was exercised for the selector fixture. [Apple UIControl target–action](https://developer.apple.com/documentation/uikit/uicontrol#Respond-to-user-interaction) · [Apple UIAction.sender](https://developer.apple.com/documentation/uikit/uiaction/sender)
