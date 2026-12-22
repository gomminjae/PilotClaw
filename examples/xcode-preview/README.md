# Run an existing SwiftUI screen with fixture data

`TargetPreview` and `FixturePreview` compile the same [PreviewTitle.swift](App/PreviewTitle.swift) screen. Each uses its own app entry point and text resource. The fixture target passes the label from [Fixture Label.txt](App/Fixture%20Label.txt) into the screen's existing initializer and bundles the same image catalog. The original target still loads [Button Label.txt](App/Button%20Label.txt).

From a clean checkout, set up the [PilotClaw toolchain](../../README.md#prerequisites). Then run the compatibility check, live preview, and export from the repository root.

```sh
project=examples/xcode-preview/TargetPreview.xcodeproj
cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw -- compat "$project" --target FixturePreview --json
cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw -- run "$project" 8986 --target FixturePreview
cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw -- export "$project" ./dist/fixture-preview --target FixturePreview
```

Open [the live preview](http://127.0.0.1:8986/?app=ios) and click **Switch fixture image**. The shared screen loads and shows the alternate image. Serve the export using the [static preview instructions](../../README.md#embed-a-uikit-preview). To compare with the native screen, run the `TargetPreview` and `FixturePreview` schemes in the iOS Simulator. Each renders the same initial image with its own button label.

To reuse another screen, give the preview target membership in the existing screen source and the resources it reads. Add a separate `@main` entry that loads fixture data and passes it through the screen's existing initializer. Give the preview entry and fixture data membership in that target. Use `--target` to select it.

`compat` reports build and first-screen failures. The browser test logs seconds from navigation to the first interactive control for live and exported previews, with compilation already complete.
