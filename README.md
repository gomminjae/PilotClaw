# PilotClaw

PilotClaw compiles SwiftUI and UIKit app source to WebAssembly and previews it in a browser. Rust lays out the view tree, renders it with WebGPU, and maps pointer coordinates to Swift controls.

## Run an iOS preview

Use Swift.org 6.4.3 and its Wasm SDK, Rust, Node.js with npm, Python 3, and a WebGPU-enabled browser. The `wasm-bindgen` CLI version matches the engine dependency. If Cargo is outside your shell's `PATH`, load `. "$HOME/.cargo/env"`.

On macOS, the Swift.org user-level installation can be selected with the following commands. [Swift Wasm SDK](https://www.swift.org/documentation/articles/wasm-getting-started.html)

```sh
export PATH="$HOME/Library/Developer/Toolchains/swift-6.4.3-RELEASE.xctoolchain/usr/bin:$PATH"
swift sdk install https://download.swift.org/swift-6.4.3-release/wasm-sdk/swift-6.4.3-RELEASE/swift-6.4.3-RELEASE_wasm.artifactbundle.tar.gz \
  --checksum 5f24408dc9737ce4cb23b7e3ed4306cabfa02cc02f22ab260b14579b955d4b12
rustup target add wasm32-unknown-unknown wasm32-wasip1
cargo install --locked wasm-bindgen-cli --version 0.2.130
```

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw -- run examples/ios-checklist
```

Open <http://127.0.0.1:8000/?app=ios>. The checklist demonstrates text input, toggling, conditional views with retained state, and a scrollable packing list. Pass a different port after the app path to run another preview. Each `run` serves its own build from a temporary directory. Use `build` in place of `run` to write assets into `web/pkg` for a server already serving `web/`.

Pass a Swift file, a directory containing the app's Swift sources, or a SwiftPM package with one executable target and no target dependencies or resources. PilotClaw stages the sources for the Wasm build and resolves `import SwiftUI` and `import UIKit` using the compatibility modules in `ios/`.

### Xcode projects

On macOS, pass an `.xcodeproj` and the application target's name with `--target`.

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw -- \
  run examples/xcode-preview/TargetPreview.xcodeproj 8012 --target TargetPreview
cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw -- \
  compat examples/xcode-preview/TargetPreview.xcodeproj --target TargetPreview --json
```

Open <http://127.0.0.1:8012/?app=ios> to see **Xcode target preview**. Both app targets share the same source folder. Each preview uses the Swift files in its target's Compile Sources phase.

Use an application target with a programmatic first screen and explicit Swift file references in Xcode groups. Convert file system synchronized folders to groups to expose their Compile Sources entries. Targets with resources, target or package product dependencies, explicit link items, or custom build steps stop at source discovery. PilotClaw uses its existing Wasm build settings for the selected sources.

### SwiftUI

Use a SwiftUI `@main App` with one `WindowGroup`. The browser runtime supports `Text`, text-labelled `Button`, `Toggle`, `TextField`, `VStack`, `HStack`, `Group`, `ForEach`, conditionals, `.padding`, `.disabled`, and an outermost vertical `ScrollView`. The checklist's app Wasm is about 56 MiB in the current build. [SwiftOpenUI](https://github.com/codelynx/SwiftOpenUI)

### UIKit

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw -- run examples/uikit-guests 8002
```

Open <http://127.0.0.1:8002/?app=ios>. Enter a name, toggle Confirmed, and click Add guest. Use the width control to change an active constraint. The sample uses `UILabel`, `UITextField`, `UISwitch`, and `UIButton` with Auto Layout and `UIAction` handlers. Its source type-checks against the Apple iOS SDK with an iOS 14 deployment target.

Use a Swift `@main UIApplicationDelegate`. The delegate can show a window directly or supply a `UIWindowSceneDelegate` through `UISceneConfiguration.delegateClass`. The window has one root `UIViewController`. PilotClaw sends its view frames and controls to the same Rust renderer used by SwiftUI. [Apple UIKit scene delegate](https://developer.apple.com/documentation/uikit/uiwindowscenedelegate)

Auto Layout supports position and dimension anchors, equalities and inequalities, multipliers, priorities, and intrinsic sizes for the supported controls. Set `translatesAutoresizingMaskIntoConstraints` to `false` on views placed by constraints. The preview preserves explicit frames on other views. Its safe area matches the viewport. Required conflicts report the constraint's `identifier` when present. [Apple NSLayoutAnchor](https://developer.apple.com/documentation/uikit/nslayoutanchor) · [Apple constraint priorities](https://developer.apple.com/documentation/uikit/nslayoutconstraint/priority)

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw -- run examples/uikit-stack 8003
```

Open <http://127.0.0.1:8003/?app=ios>. **Add item** and **Remove item** change the arranged subviews. **Switch axis** is a button inside the stack that changes the layout between horizontal and vertical. `UIStackView` supports fixed spacing and `.fill` alignment and distribution. Use `removeArrangedSubview(_:)` to stop arranging a view, and `removeFromSuperview()` to remove it from the screen. [Apple UIStackView](https://developer.apple.com/documentation/uikit/uistackview)

For programmatic button handlers, use `addAction(_:for:)` with a `UIAction`. The selector-based `addTarget(_:action:for:)` fixture passes Apple SDK type-checking and fails at Wasm compilation. See the [target–action fixtures and reproduction steps](examples/uikit-target-action/README.md).

### Static UIKit storyboard

Generate a Swift app from the standalone storyboard, then pass that file to the preview CLI. Rerun both commands after editing the storyboard.

```sh
python3 scripts/prepare_storyboard.py examples/uikit-storyboard/Main.storyboard examples/uikit-storyboard/.build/StoryboardApp.swift
cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw -- run examples/uikit-storyboard/.build/StoryboardApp.swift 8004
```

Open <http://127.0.0.1:8004/?app=ios>. The heading sits above a blue nested view containing **Open studio** and **Today at 10:00**. In the 320 × 420 preview, the blue view starts at (24, 72) and measures 272 × 104.

The importer handles one initial `UIViewController` with `UIView` and single-line `UILabel` subviews, explicit frames and sRGB colors, and positional and size constraints. It supports safe-area anchors, priorities, and numeric dimension multipliers. Unsupported features such as custom classes, outlets, actions, and segues stop preparation with a diagnostic naming the storyboard element or connection.

## Embed a UIKit preview

With the same toolchain as `run`, export the guest list to a new or empty directory of your choice.

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw -- \
  export examples/uikit-guests ./dist/guest-list
```

Upload the directory to your static host, keeping `index.html`, the JavaScript and CSS, and the `pkg/` tree together. The `pkg/` tree includes the OFL notices for fonts embedded in Wasm. The preview loads the app automatically. Relative asset URLs let you serve it at a nested path such as `/demos/uikit/guest-list/`.

```html
<iframe
  src="https://previews.example.com/demos/uikit/guest-list/index.html"
  title="Interactive UIKit guest list"
  loading="lazy"
  style="display: block; width: 100%; max-width: 336px; height: 440px; margin-inline: auto; border: 0;"
></iframe>
```

- Serve the article and preview over HTTPS in production. The reader's browser needs WebGPU enabled and a usable device. The frame displays a message if it cannot initialize WebGPU. Loopback URLs such as `http://127.0.0.1` work for local testing. [WebGPU](https://developer.mozilla.org/en-US/docs/Web/API/WebGPU_API) · [Secure contexts](https://developer.mozilla.org/en-US/docs/Web/Security/Defenses/Secure_Contexts)
- Allow the article origin to frame the preview. On the preview response, avoid a blocking `X-Frame-Options` header and allow the article origin in any CSP `frame-ancestors` directive. If the article uses CSP `frame-src`, allow the preview origin there. [CSP frame embedding](https://developer.mozilla.org/en-US/docs/Web/HTTP/Reference/Headers/Content-Security-Policy/frame-ancestors)
- Serve both `.wasm` files with `Content-Type: application/wasm`. The iframe loads the assets from the preview host. [Streaming WebAssembly](https://developer.mozilla.org/en-US/docs/WebAssembly/Reference/JavaScript_interface/instantiateStreaming_static)

## Check app compatibility

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw -- compat examples/ios-checklist --json
```

`compat` compiles the app for Wasm, mounts its first screen, and runs Rust layout on the resulting view tree. Compile diagnostics refer to the original source paths. `--json` reports the result and the stage (`source`, `swift-build`, or `first-screen`). A failed check exits with status 1. Views reached only through later interactions are checked when they render in the preview.

The [Apple framework compatibility baseline](examples/apple-framework-compat/README.md) compares Apple SDK type-checking with `compat --json` for Foundation, CoreGraphics, and Combine.

## Browser smoke tests

Run this command from the repository root with the preview toolchain on `PATH`, Node.js 20 or newer, and Google Chrome with WebGPU available in headless mode.

```sh
npm --prefix tests/browser ci && npm --prefix tests/browser test
```

The suite starts the SwiftUI checklist and UIKit guest list with `pilotclaw run` on ports 8010 and 8011, which must be free. It checks summary visibility and retained checklist state, guest form submission, and the Add guest button's width change. Startup failures, timeouts, and failed assertions exit nonzero and report the example and failing step.

## Engine fixtures

To open the rectangle fixture and the original SwiftUI counter, build the web assets and serve `web/`.

```sh
cargo test --workspace --locked --manifest-path engine/Cargo.toml
cargo build --lib --locked --manifest-path engine/Cargo.toml --target wasm32-unknown-unknown --release
wasm-bindgen --target web --out-dir web/pkg engine/target/wasm32-unknown-unknown/release/pilotclaw_engine.wasm
sh examples/swift-counter/build.sh
python3 -m http.server --bind 127.0.0.1 --directory web 8000
```

Open the [rectangle fixture](http://127.0.0.1:8000) or the [SwiftUI counter](http://127.0.0.1:8000/?app=counter).

## Design

- **Rust and WebAssembly.** The scene and hit test run in the browser build and in native Rust tests. The browser bindings live in `engine/src/browser.rs`.
- **wgpu and Vello GPU.** wgpu creates the browser surface and GPU device. Vello turns the scene's geometry into draw commands. The engine uses wgpu 30 to match Vello GPU 0.5. Vello's own CI builds a WebGPU demo from the Rust Wasm target. [wgpu on the web](https://wgpu.rs/doc/wgpu/documentation/platforms/web/index.html) · [Vello web build](https://github.com/linebender/vello/blob/main/.github/workflows/web-demo.yml)
- **Swift app integration.** Swift evaluates the app's view tree and publishes it over WASI. Rust returns the accessible control bounds and handles canvas hit testing. The browser dispatches actions and editable values to Swift, which publishes an updated tree with retained state. [Swift Wasm SDK](https://www.swift.org/documentation/articles/wasm-getting-started.html) · [Browser WASI adapter](https://github.com/bjorn3/browser_wasi_shim)
- **UIKit Auto Layout.** `engine/layout` compiles into a Rust library linked into the Swift Wasm guest. UIKit applies the solved frames before layout callbacks. The browser renderer then uses those frames for drawing and hit testing. [Rust WASIp1 target](https://doc.rust-lang.org/rustc/platform-support/wasm32-wasip1.html)
- **Text.** Single-line labels and controls share Rustybuzz shaping across canvas rendering, SwiftUI measurement, and UIKit intrinsic sizing. Atkinson Hyperlegible is the primary face and a Noto Sans KR subset covers Hangul. Both iOS examples include the same mixed-script label with a combining mark. [Bundled fonts](engine/assets/README.md)

## Backlog

- Broader UIKit storyboard, Objective-C selector, layout, and view support.
- Broader Xcode project support and compatibility for other Apple frameworks.
- Android Kotlin/Compose support.
