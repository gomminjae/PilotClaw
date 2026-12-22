# SwiftUI trail catalog

The `TrailCatalogPreview` Xcode target builds the same [list and detail views](TrailCatalog.swift) for iOS and PilotClaw. Following the [fixture-backed entry pattern](../xcode-preview/README.md), its dedicated [app entry](TrailCatalogPreviewApp.swift) reads [Trails.json](Trails.json) from the app bundle and passes the decoded trails into `TrailCatalog`. The target also bundles the illustrations in `TrailArt.xcassets`.

## Run the sample

Open `TrailCatalogPreview.xcodeproj` in Xcode and run the `TrailCatalogPreview` scheme on an iOS simulator. For the browser, use macOS with Xcode and the [PilotClaw toolchain](../../README.md#prerequisites). Run the preview from the repository root.

```sh
project=examples/ios-trail-catalog/TrailCatalogPreview.xcodeproj
cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw -- run "$project" --target TrailCatalogPreview
```

Open [the live preview](http://127.0.0.1:8000/?app=ios), scroll to **Juniper Ridge**, and open its detail. Select **Add favorite** and go back. The list returns to the same position and shows a filled heart next to the saved trail. Reopen the detail to remove the favorite. Favorites live in memory and reset when the preview reloads.

## Export and embed

From the repository root, export the same target and serve the output over HTTP for a local check.

```sh
project=examples/ios-trail-catalog/TrailCatalogPreview.xcodeproj
cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw -- \
  export "$project" ./dist/demos/trail-catalog --target TrailCatalogPreview
python3 -m http.server --bind 127.0.0.1 --directory ./dist 8001
```

Open [the local export](http://127.0.0.1:8001/demos/trail-catalog/index.html). To embed it locally, use that URL as the iframe's `src`. For a hosted article, upload the entire export directory, including `pkg/`, and use its HTTPS URL.

```html
<iframe
  src="https://previews.example.com/demos/trail-catalog/index.html"
  title="Interactive trail catalog"
  loading="lazy"
  style="display: block; width: 100%; max-width: 336px; height: 440px; border: 0;"
></iframe>
```

Serve the Wasm files as `application/wasm` and allow the article origin to frame the preview. The browser needs WebGPU. See the [static hosting requirements](../../README.md#embed-a-uikit-preview).

## Verify the browser flow

With Chrome installed and the preview toolchain on `PATH`, run the live and iframe checks from the repository root.

```sh
npm --prefix tests/browser ci
npm --prefix tests/browser test -- --project=ios-trail-catalog --project=ios-trail-catalog-export
```
