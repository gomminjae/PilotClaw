# Host SwiftUI from UIKit

A UIKit container embeds a SwiftUI counter and text field, updates the same hosting controller's root, and presents a second host. Dismiss the presented panel from its SwiftUI button. The contained host also embeds a UIKit label through `UIViewControllerRepresentable`.

## Chrome export

From the repository root, run the export smoke test. It invokes the standard CLI and serves the static output to Chrome.

```sh
npm --prefix tests/browser ci
npm --prefix tests/browser test -- --project uikit-hosting-controller-export
```

The test opens the exported `/`, clicks the SwiftUI counter by pointer coordinates, activates it with Enter, and types into the text field. It checks accessibility labels, placement in the UIKit child frame, the fitted sizes, mounted state after root replacement and reattachment, dismissal, and a hosting controller assigned as the window root.

## Apple SDK reference

Set `HOSTING_SIMULATOR` to a booted arm64 iOS Simulator and run these commands from the repository root with Xcode selected. The reference builds the same source with Apple's UIKit and SwiftUI.

```sh
fixture=examples/uikit-hosting-controller
reference="$PWD/ios/.build/hosting-reference"
app="$reference/HostingReference.app"
mkdir -p "$app"
cp "$fixture/Info.plist" "$fixture/Resources/HostingMark.png" "$app/"
xcrun --sdk iphonesimulator swiftc \
  -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
  -target arm64-apple-ios18.0-simulator -swift-version 6 -parse-as-library \
  -module-cache-path "$reference/ModuleCache" \
  "$fixture/HostingApp.swift" -o "$app/HostingReference"
xcrun simctl install "$HOSTING_SIMULATOR" "$app"
: > "$reference/native.log"
xcrun simctl launch --terminate-running-process --stderr="$reference/native.log" \
  "$HOSTING_SIMULATOR" local.pilotclaw.hosting-reference --verify-hosting
```

`PILOTCLAW_NATIVE_HOSTING_PASSED` in the simulator log confirms assertions for initialization, image and panel sizing, state across root replacement, containment and appearance, presentation, SwiftUI dismissal, and becoming the window root.
