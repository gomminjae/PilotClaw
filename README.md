<h1 align="center">
  <img src="docs/images/inlay-logo.png" alt="Inlay" width="340">
</h1>

<p align="center"><strong>Interactive SwiftUI, UIKit, and Expo previews for the web.</strong></p>

Use a local Xcode project, Swift code, a public GitHub Swift file URL, or an Expo project from your computer or GitHub. Try the app in your browser and embed it in a blog post or documentation page.

![Inlay studio with Swift source on the left and a running trail card on the right](docs/images/inlay-studio.png)

[Try live demos](https://gomminjae.github.io/inlay/) · [Start the studio](#build-an-interactive-preview) · [Embed a preview](#embed-a-uikit-preview) · [Check app compatibility](#check-app-compatibility)

## Build an interactive preview

### Homebrew

On an Apple silicon Mac with macOS 14 or later, install [Swift.org 6.4.3](https://www.swift.org/install/macos/), then install Inlay and its Swift WebAssembly SDK.

```sh
brew tap gomminjae/tap
brew trust --formula gomminjae/tap/inlay
brew install gomminjae/tap/inlay
inlay setup
inlay studio
```

The Homebrew package includes both WebAssembly engines and the browser adapter. It runs from any directory. Homebrew 7 requires the explicit formula trust step.

### From source

With the [preview toolchain](#prerequisites) installed, clone Inlay and start the studio.

```sh
git clone https://github.com/gomminjae/inlay.git
cd inlay
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- studio
```

1. **Choose a project type.** For Xcode, paste a local `.xcodeproj` or `.xcworkspace` path, choose **Find app targets**, and select an app target. For Swift source, paste a SwiftUI `ContentView`, a Swift app entry point, or a public GitHub `.swift` file URL. For Expo, enter a local folder or a public GitHub repository URL.
2. **Build preview** and try the running app. Inlay checks the sources, Wasm build, and first iOS render during export. The studio shows the stage and diagnostics when an iOS build fails. Each standalone build goes into its own folder in `dist/previews` and runs on a separate local port from the editor.
3. **Copy link** or **Copy embed code** to share the preview. For access from another device, publish to GitHub Pages or set the HTTPS URL where you will host the exports and upload the entire output directory.

```sh
inlay studio --output ./dist/previews --base-url https://previews.example.com/apps/
```

See the [static hosting requirements](#embed-a-uikit-preview) for WebAssembly serving and iframe settings.

### React Native with Expo

Install the Node.js version supported by your Expo SDK and select **React Native / Expo** in the studio. Enter a local project folder with its dependencies installed, or paste a public repository URL such as `https://github.com/owner/repo`. Choose **Build preview**, try the app, then **Copy embed code**.

GitHub imports check out the repository's default branch and expect the Expo app at the root with `package.json` and an npm lockfile. Inlay installs the locked dependencies with lifecycle scripts disabled, then runs the Expo build locally. Use repositories you trust. [npm ci](https://docs.npmjs.com/cli/commands/npm-ci/)

Inlay uses the project's installed Expo CLI to run a Metro web export in a temporary copy. The preview needs a standalone project with browser-compatible modules and routes that can run on a static host. For projects configured with `web.output: "server"`, Inlay exports the preview in `static` mode. API routes and request-time rendering require a separate server. [Expo web export](https://docs.expo.dev/guides/publishing-websites/)

For a public iframe, set `--base-url` before building. Upload the output directory to that address and keep the generated folder names so the app can find its bundled assets. When using Expo Router, configure your static host for the app's [web output mode](https://docs.expo.dev/guides/publishing-websites/).

### Publish previews to GitHub Pages

In a static site repository you can push to, configure public GitHub Pages to **Deploy from a branch** and put an empty `.nojekyll` file in its publishing folder. Use the repo's root or its `docs/` folder. GitHub Pages uses this file to serve bundles such as Expo's `_expo` directory. [GitHub Pages publishing sources](https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site)

Sign in with `gh auth login`, configure your Git commit identity, and start Studio with that site's repository.

```sh
inlay studio --pages owner/preview-site
```

Build a Swift or Expo preview and select **Publish to GitHub Pages**. Studio adds that export to `inlay-previews/` on the publishing branch and switches the embed code to its public URL. Copy the iframe code or use **Open public preview** once GitHub Pages finishes deploying.

GitHub accepts files up to 100 MiB and GitHub Pages limits published sites to 1 GB. For larger exports, use `--base-url` with another static host. [GitHub file limits](https://docs.github.com/en/repositories/working-with-files/managing-large-files/about-large-files-on-github) · [GitHub Pages limits](https://docs.github.com/en/pages/getting-started-with-github-pages/github-pages-limits)

## UIKit guest list quickstart

### Prerequisites

Install the Swift.org 6.4.3 toolchain, Rust and Cargo through `rustup`, Node.js with npm, and Python 3. Use a browser with WebGPU enabled. If Cargo is outside your shell's `PATH`, load `. "$HOME/.cargo/env"`.

Make sure `swift` resolves to the Swift.org toolchain. On macOS, if you installed it under your home directory, select it in your current shell.

```sh
export PATH="$HOME/Library/Developer/Toolchains/swift-6.4.3-RELEASE.xctoolchain/usr/bin:$PATH"
```

Install the matching Swift Wasm SDK, both Rust Wasm targets, and the `wasm-bindgen` CLI version pinned by the engine. [Swift Wasm SDK](https://www.swift.org/documentation/articles/wasm-getting-started.html)

```sh
swift sdk install https://download.swift.org/swift-6.4.3-release/wasm-sdk/swift-6.4.3-RELEASE/swift-6.4.3-RELEASE_wasm.artifactbundle.tar.gz \
  --checksum 5f24408dc9737ce4cb23b7e3ed4306cabfa02cc02f22ab260b14579b955d4b12
rustup target add wasm32-unknown-unknown wasm32-wasip1
cargo install --locked wasm-bindgen-cli --version 0.2.130
```

### Open the preview

Run this command from the root of your checkout.

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/uikit-guests
```

Leave the command running and open <http://127.0.0.1:8000/?app=ios>. Enter **Ada** in **Guest name**, turn on **Confirmed**, and click **Add guest**. The counter changes from **Guests: 0** to **Guests: 1**, and the name and confirmation fields reset. Press Ctrl+C in the terminal to stop the server.

## Run an iOS preview

Source builds also provide the `pilotclaw` command for existing scripts.

| Command | When to use it |
| --- | --- |
| `run <source> [port]` | Build and serve an interactive preview on `127.0.0.1`. |
| `compat <source> --json` | Compile for Wasm, mount the first screen, and check its layout. See [Check app compatibility](#check-app-compatibility). |
| `studio` | Build a Swift or Expo preview with copyable embed code. |
| `export <source> <output-directory>` | Package a static preview for hosting and embedding in a blog. See [Embed a UIKit preview](#embed-a-uikit-preview). |

Each `run` serves its own build from a temporary directory. It defaults to port `8000`. Pass a different port after the source path to run another preview. Use `build` in place of `run` to write assets into `web/pkg` for a server already serving `web/`.

Pass a Swift file, a directory containing the app's Swift sources, or a SwiftPM package with one executable target and no target dependencies or resources. Inlay stages the sources for the Wasm build and resolves `import SwiftUI` and `import UIKit` using the compatibility modules in `ios/`.

On macOS, Wasm previews can use Foundation's `#Predicate` and `#Expression` when the Xcode selected by `xcode-select` or `DEVELOPER_DIR` provides `FoundationMacros` and `swift-plugin-server`. Try the [filtering example](examples/ios-foundation-macros/FoundationMacrosApp.swift) with `inlay run examples/ios-foundation-macros`. Ordinary Wasm previews can run without Xcode.

### Xcode projects

On macOS, open an Xcode project or workspace in Studio or pass it with `--target <application-target-name>` to `run`, `compat`, or `export`. The `inlay targets <path>` command lists app targets and their owning projects as JSON. Use `--target-project <path-to-xcodeproj>` when workspace projects have app targets with the same name.

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- \
  run examples/xcode-preview/TargetPreview.xcodeproj 8012 --target TargetPreview
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- \
  compat examples/xcode-preview/TargetPreview.xcodeproj --target TargetPreview --json
```

Open <http://127.0.0.1:8012/?app=ios> to see **Xcode target preview**. Both app targets share the same source folder. Each preview uses the Swift files in its target's Compile Sources phase.

Use an application target with a programmatic first screen. Inlay reads explicit Compile Sources entries and automatically discovers Swift files in the target's synchronized folders. Local Swift framework and library targets build under their Xcode module names. Inlay follows Target Dependencies, explicit Xcode product references, and linked products from the projects in the selected workspace. Workspace project and source paths must stay inside the directory containing the workspace. Compatibility diagnostics identify unsupported scripts, binary frameworks, unresolved targets, and Swift package products. Copy Bundle Resources supports asset catalogs and OpenType fonts on the application target.

Local library targets with portable C sources also build under their Xcode module names. Inlay exposes headers marked Public to Swift and carries C preprocessor definitions, in-project header search paths, and the C language standard into the Wasm build. Keep C sources in a separate library target.

Xcode synchronized folders support nested Swift files, app asset catalogs and fonts, and target membership exclusions. Use explicit build phases for other supported resources. Inlay reports unsupported entries, build-phase exceptions, and file-specific settings during source discovery.

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- \
  run examples/xcode-synchronized/SynchronizedPreview.xcodeproj 8025 --target SynchronizedPreview
```

Open <http://127.0.0.1:8025/?app=ios> and click **Tap** to increment the counter.

The [dependency preview](examples/xcode-dependencies/DependencyPreview.xcodeproj/project.pbxproj) builds a SwiftUI app through two local Swift frameworks.

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- \
  run examples/xcode-dependencies/DependencyPreview.xcodeproj 8026 --target DependencyPreview
```

The workspace example uses the same dependencies from a separate application project.

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- \
  run examples/xcode-dependencies/DependencyPreview.xcworkspace 8027 --target WorkspacePreview
```

Use `Image("PreviewArt/Badge")` to load a PNG, JPEG, or single-page PDF image set from an asset catalog in the selected target's Copy Bundle Resources phase. Inlay honors group namespaces and selects iPhone Any Appearance assets, falling back to Universal. Both `run` and `export` include the available 1x, 2x, and 3x variants for that idiom. The preview selects the smallest available scale that meets the display density, or uses the highest available scale, and loads it when a view references it. Single-page PDFs render to 3x textures with their original point size and transparency. SVG and appearance-specific variants require further support. [Apple image set format](https://developer.apple.com/library/archive/documentation/Xcode/Reference/xcode_ref-Asset_Catalog_Format/ImageSetType.html) · [Apple asset groups](https://developer.apple.com/library/archive/documentation/Xcode/Reference/xcode_ref-Asset_Catalog_Format/GroupType.html)

Inlay reports native iOS SDK frameworks and libraries from Link Binary With Libraries on stderr and omits those declarations from the Wasm link. The guest Swift compiler and linker still check the imports and symbols used by the staged source. `compat --json` keeps its report on stdout.

Project Swift macros use a macOS tool target with `SDKROOT = macosx` and a declared dependency reachable from the consumer. Add `-load-plugin-executable $(BUILT_PRODUCTS_DIR)/Tool#Module` to that consumer's `OTHER_SWIFT_FLAGS`. Inlay stages Swift sources for the tool and its Swift-only macOS library dependencies, builds them with the selected Swift toolchain and the Xcode macOS SDK, and passes the executable to the WASI compiler for that consumer. It recognizes Tuist's generated macro copy phase when its commands and paths match the declared tool. A prebuilt macOS executable can also be declared with an absolute path or a `$(SRCROOT)/...` path inside the Xcode input directory. This is useful for tools that depend on mixed-language libraries or build steps outside the source importer.

### SwiftUI

On macOS with an Xcode installation that ships `PreviewsMacros`, ordinary WASI app builds expand named and unnamed SwiftUI `#Preview` declarations using the selected Xcode's host plug-in. Each generated registry factory returns a main-actor preview whose name and view are available through `name` and `makeView()`. The browser starts the app's normal `@main` entry point. [SwiftUI preview macro example](examples/ios-preview-macro/PreviewMacroApp.swift)

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/ios-checklist
```

Open <http://127.0.0.1:8000/?app=ios>. The checklist demonstrates text input, toggling, conditional views with retained state, and a scrollable packing list.

The [SwiftUI trail catalog](examples/ios-trail-catalog/README.md) shares its list and detail views between native iOS and the web preview. It shows how to load bundled fixture data and images, and how to embed the interactive export in an iframe.

Use a SwiftUI `@main App` with one `WindowGroup`. The browser runtime supports `Text`, `Button` with text or a view label, `Toggle`, `TextField`, `VStack`, `HStack`, `Group`, `ForEach`, conditionals, `.padding`, `.disabled`, and vertical, horizontal, and two-axis `ScrollView`. The checklist's app Wasm is about 56 MiB in the current build. [SwiftOpenUI](https://github.com/codelynx/SwiftOpenUI)

Use `SecureField(_:text:)` for masked text entry. The preview binds a browser password input and masks the canvas value when focus moves away. [Secure field preview](examples/ios-secure-field/SecureFieldApp.swift)

Use `.keyboardType(_:)` and `.submitLabel(_:)` to provide browser keyboard hints. Press Enter in a SwiftUI text or secure field to trigger `.onSubmit`. Apply `.submitScope()` to limit the action to its subtree. [Keyboard submission preview](examples/ios-keyboard-submit/KeyboardApp.swift)

SwiftUI previews support fixed and flexible frames, stack alignment and `Spacer`. Put a frame inside a button label to size the visible control. For an interactive preview at a different logical size, append `width` and `height` to the preview URL, for example `/?app=ios&width=560&height=240`.

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/ios-layout 8017
```

In a `GeometryReader` builder, `proxy.size` is the reader's laid-out size in points. The reader takes the proposed length on each finite axis and uses a 10-point ideal length on an unspecified axis, such as the scrolling axis inside a `ScrollView`. Its content starts at the top-leading corner. `frame(in: .local)` uses a zero origin. `frame(in: .global)` uses the preview's origin and includes ancestor placement and scroll offsets.

`proxy.safeAreaInsets` reports the reader's laid-out safe area. An explicit environment override takes precedence. Geometry builders receive layout frames, with animation interpolating the presentation separately. See the [geometry reader example and compatibility checks](examples/ios-geometry-reader/README.md).

Use `.ignoresSafeArea` or `.edgesIgnoringSafeArea` to extend content into selected safe-area edges and `.safeAreaInset` to reserve edge space. The browser preview accepts container insets in logical points through `safeArea=top,leading,bottom,trailing`. The default browser host supplies zero system and keyboard insets. See the [asymmetric safe-area fixture and native measurements](examples/ios-safe-area/README.md).

For a standalone preview, place PNG and JPEG files under `Resources/` in the app source directory. Use `Image("cover")` for an unambiguous asset name or `Image(resource: "cover.png")` to name a file explicitly. Images use their intrinsic dimensions and preserve transparency. Use `.resizable().frame(width:height:)` when the image should fill a fixed size. Use `.scaledToFit()` to preserve its proportions inside a different-sized frame. The image resources ship with both `run` and `export`.

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/ios-images 8014
```

Scroll views can be nested or placed beside each other. Each viewport maintains its own scroll position, clips its content, and keeps browser controls aligned with the rendered views. Navigation restores the active page's scroll positions and focus. Run the nested scroll example and swipe a carousel or scroll the feed.

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/ios-scroll 8120
```

Open <http://127.0.0.1:8120/?app=ios>. [Nested SwiftUI scroll example](examples/ios-scroll/ScrollApp.swift)

Each SwiftUI `ScrollView` has a retained UIKit `UIScrollView` in the preview hierarchy. Its frame, content size, scrolling state, and offset follow the browser viewport. UIKit code can use `UIScrollViewDelegate` or `setContentOffset(_:animated:)`. [UIKit backing fixture](examples/ios-scroll-backing/README.md)

Use `List { ... }` for a vertically scrolling collection of static and `ForEach` rows. The preview lays out all rows upfront, aligns them to the leading edge, and keeps row state as you scroll. Click a row to increment its counter in the [List preview](examples/ios-list/ListApp.swift).

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/ios-list 8118
```

Open <http://127.0.0.1:8118/?app=ios>.

Use `Form` and `Section` for scrollable settings with text or view headers and footers. `Slider` supports continuous or stepped floating-point bindings and pointer editing callbacks. `Stepper` supports bounded and unbounded strideable bindings and action closures with one step per browser button activation. Compact `DatePicker` uses the preview's Gregorian calendar and `timeZone` environment for date, time, or combined edits. `ColorPicker` uses an sRGB swatch and, by default, a separate opacity slider. The [standard forms example](examples/ios-standard-forms/StandardFormsApp.swift) shares its source between native SwiftUI and the browser preview.

Use `.swipeActions(edge:allowsFullSwipe:content:)` on a row to reveal its buttons with a horizontal drag. Press Tab to reach the row's **Show row actions** button, then press Enter or Space to reveal both edges. A downward pull from the top of a `.refreshable` list runs its async action and shows progress until it finishes. [List actions fixture](examples/ios-list-actions/ListActionsApp.swift)

Use `ForEach.onMove(perform:)` in a SwiftUI list and update the backing collection with the offsets from the callback. The browser provides drag and keyboard controls for these rows. `.draggable` and `.dropDestination(for:action:isTargeted:)` can transfer typed values such as strings between views in the same preview. Try `inlay run examples/ios-list-reorder`. The local operation passes the value directly within the preview.

Use `LazyVGrid` with fixed, flexible, or adaptive `GridItem` columns. The grid measures each row from its tallest cell and uses a column's spacing after that column. Put a vertical `ScrollView` around the grid, including inside a stack with a fixed header. Buttons with image-and-text labels use the label's layout for drawing and input. The browser preview currently builds all grid cells upfront. [Apple LazyVGrid](https://developer.apple.com/documentation/swiftui/lazyvgrid)

The browser skips drawing rows wholly outside the scroll clip while retaining the layout and state of the list or grid.

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/ios-grid 8032
```

Use `AnyLayout` with `HStackLayout` and `VStackLayout` to change axes while retaining child state and focus. The preview reports a compact horizontal size class below 600 logical points and a regular size class at 600 points and above. Set the logical viewport with `?app=ios&width=800&height=560` or override the size class for a subtree with `.environment(\.horizontalSizeClass, ...)`. [Apple AnyLayout](https://developer.apple.com/documentation/swiftui/anylayout)

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/ios-adaptive-layout 8046
```

Use `NavigationStack(path:)` with a typed collection or a `NavigationPath`. Register a destination inside the stack with `.navigationDestination(for:)`, then append values in a Swift action or use `NavigationLink(value:)`. Returning to a page keeps its Swift state and its scroll position. Titles, inline and large title modes, the Back button, and the `dismiss` environment action work in the preview. [Apple navigation stack](https://developer.apple.com/documentation/swiftui/understanding-the-navigation-stack)

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/ios-navigation 8034
```

`NavigationSplitView` displays two or three columns in regular widths and one column at a time in compact widths. Bind a single selection with `List(selection:)` and use value links or tagged rows to update the next column. Use `columnVisibility` to control the regular layout and `preferredCompactColumn` to choose the active compact column. `ToolbarItem` and `ToolbarItemGroup` place actions in the active page's navigation or bottom bar. Use `.searchable(text:placement:prompt:)` for an editable search field backed by your Swift binding. Try the [navigation chrome example](examples/ios-navigation-chrome/NavigationChromeApp.swift) at widths of 390 and 1024 points.

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/ios-navigation-chrome 8949
```

Use `TabView(selection:)` with tagged `.tabItem` views or use `Tab` in a `TabView`. The browser tab bar shows text labels, and each tab keeps its Swift state when you switch away. `Picker` supports tagged choices, menu selection and segmented buttons. `TextEditor(text:)` uses a multiline browser text input and supports an explicit accessibility label. Try the [field notes example](examples/ios-app-controls/AppControls.swift) to switch tabs, change the priority, and edit a draft.

Swift `Task` jobs run on the browser event loop and can update the preview after an action returns. Suspended jobs can resume after a Swift clock delay, and cancellation is handled by the Swift runtime. The CLI’s first-screen check validates the synchronous mount. [Swift WebAssembly concurrency](https://docs.swift.org/latest/documentation/wasmguide/)

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/ios-async 8035
```

SwiftUI `.onAppear` and `.onDisappear` follow mounted views, including pages covered by navigation. A view's `.task` starts on appearance and is cancelled on disappearance. Use `.task(id:)` to cancel and restart it when an `Equatable` request changes. [Apple SwiftUI task](https://developer.apple.com/documentation/swiftui/view/task%28id%3Aname%3Apriority%3Afile%3Aline%3A_%3A%29)

`TimelineView` supports periodic, explicit, every-minute, and pausable animation schedules. The preview updates from scheduled dates while the view is mounted and visible. [Timeline preview](examples/ios-timeline-view/TimelineApp.swift)

SwiftUI previews recognize `TapGesture`, `SpatialTapGesture`, `LongPressGesture`, and `DragGesture`, including tap counts, press duration and movement tolerance, and local or global gesture positions. Use `MagnifyGesture` and `RotateGesture` with two touch points. The corresponding legacy magnification and rotation gestures also work. `.simultaneousGesture` can observe a gesture alongside a view action, and `.highPriorityGesture` can consume a pointer interaction before the underlying button. `@GestureState` with `.updating` resets temporary values when the gesture ends or is cancelled. [Gestures preview](examples/ios-gestures/GesturesApp.swift)

Drag a view with `.gesture(DragGesture())` to receive positions and translation through `.onChanged` and `.onEnded`. Touch users can still scroll vertically. The preview gives the drag value a browser-derived velocity and position estimate. `.onChange(of:)` observes value changes while a view is mounted, and changing a view's `.id` resets its state. [Drag preview](examples/ios-drag/DragApp.swift)

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/ios-task-lifecycle 8037
```

The Wasm preview supports Combine's core publishers through OpenCombine. A SwiftUI `@StateObject` is initialized on first use and retained for the view's identity. `@ObservedObject` and `@EnvironmentObject` can share that model, and its `@Published` properties expose publishers. [Observable model preview](examples/ios-observable/ObservableApp.swift)

The preview restores `@AppStorage` preferences from browser local storage and `@SceneStorage` values from session storage in the same browser tab. Each app preview has its own keys. Use the standard key-based property wrappers and their bindings for lightweight values. If the browser denies storage, values remain available until the preview reloads. [Preferences preview](examples/ios-preference-storage/PreferenceStorageApp.swift)

SwiftUI apps can use `@UIApplicationDelegateAdaptor` for launch and scene connection callbacks. Observable delegates are available to views through `@EnvironmentObject`. The browser maps page visibility and focus to `@Environment(\.scenePhase)` for rendered views. [Application delegate adaptor](https://developer.apple.com/documentation/swiftui/uiapplicationdelegateadaptor) · [Scene phases](https://developer.apple.com/documentation/swiftui/scenephase)

`fullScreenCover(isPresented:)` and `fullScreenCover(item:)` present a view across the browser viewport. The presented view can use `@Environment(\.dismiss)`; dismissing restores the presenting view's state, scroll position, and focus. A different item ID creates a new presentation. [Full-screen cover preview](examples/ios-fullscreen-cover/CoverApp.swift) · [Apple full-screen covers](https://developer.apple.com/documentation/swiftui/modal-presentations)

SwiftUI `.onReceive` subscribes to Combine publishers with `Failure == Never`. A subscription stays active while a navigation page is covered and ends when its view leaves the hierarchy. When an opaque publisher value has no equality check, the preview reconnects it on a published frame. [Publisher preview](examples/ios-publisher/PublisherApp.swift), [Apple SwiftUI onReceive](https://developer.apple.com/documentation/swiftui/view/onreceive%28_%3Aperform%3A%29)

SwiftUI previews honor foreground and solid color background modifiers, including opacity. Nested foreground colors take precedence and backgrounds follow the modified view bounds. See [the color preview](examples/ios-colors/ColorsApp.swift).

Use native SwiftUI spellings such as `.background(.ultraThinMaterial)` or `.background(.regularMaterial, in: .capsule)`. The browser draws the five material thicknesses and `Material.bar` with different translucencies in light and dark appearance. Rectangular material backgrounds can extend their paint into selected safe-area edges while the content keeps its layout. [Apple Material](https://developer.apple.com/documentation/swiftui/material/)

For iOS 26 and later source, `.glassEffect()` draws regular glass in a capsule. Choose `.clear` for a lighter surface, `.identity` for no effect, and `.tint(_:)` to add color. The browser uses its own translucent gradients and rim lighting. Material and glass use the existing rectangle, rounded rectangle, circle, and capsule paths. Other shapes use the view's rectangular bounds. [Apple Liquid Glass](https://developer.apple.com/documentation/SwiftUI/Applying-Liquid-Glass-to-custom-views)

Backdrop blur, refraction, and vibrancy are outside the browser renderer's scope. `GlassEffectContainer`, `.glassEffectID`, `.glassEffectUnion`, and `.glassEffectTransition` let the same source compile in the browser, where surfaces render independently without merging or morphing. `.interactive()` keeps the browser surface static. The wrapped view provides hit testing, keyboard focus, and accessibility.

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- \
  run examples/ios-material-effects 8955
```

Open the [material and glass preview](http://127.0.0.1:8955/?app=ios) to compare the surfaces over two background colors. Tap **Add** or **Behind** to update their counters, or enter a name. [Sample source](examples/ios-material-effects/MaterialEffectsApp.swift)

Use `Canvas` with solid `GraphicsContext` fills and strokes to draw vector paths. The renderer supports rectangles, ellipses, lines, cubic curves, and arcs from `Path`. Drawing follows the context transform and opacity and is clipped to the canvas. [Canvas preview](examples/ios-canvas/CanvasApp.swift)

`Rectangle`, `RoundedRectangle`, and `Circle` support solid fills, strokes, inset borders, and clipping. Use `background` and `overlay` to layer shapes around a view. Use `clipShape`, `clipped`, or `cornerRadius` at the point where the clip should take effect. See [the shapes preview](examples/ios-shapes/ShapesApp.swift).

Use `.offset(x:y:)` or `.offset(CGSize)` to move drawn content and its controls while keeping its original size and position in the parent layout. [Apple offset documentation](https://developer.apple.com/documentation/swiftui/view/offset%28x%3Ay%3A%29)

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/ios-offsets 8039
```

Use `withAnimation` with a linear, ease-in, ease-out, or ease-in-out curve to animate the geometry of existing views. The canvas, view clip bounds, and input regions advance together. An interrupted movement can animate from the current on-screen position to a new target. [Apple withAnimation documentation](https://developer.apple.com/documentation/swiftui/withanimation%28_%3A_%3A%29)

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/ios-animation 8041
```

Use `.opacity(_:)` to fade a view. Inlay composites canvas content in the modified subtree as a layer, and nested layers multiply. Use `withAnimation` or an enclosing `.animation(_:value:)` to interpolate changes. A fully transparent view keeps its layout and accessibility elements and lets pointer events pass through. [Apple opacity documentation](https://developer.apple.com/documentation/swiftui/view/opacity%28_%3A%29)

SwiftUI browser previews animate insertion and removal with `.transition(.opacity)` and `.transition(.move(edge:))`. Combine them with `.combined(with:)`. Use `withAnimation` or attach `.animation(_:value:)` to a container that remains present when its children change. Removed views leave hit testing and accessibility immediately, while the renderer finishes drawing their transition. [Apple SwiftUI transitions](https://developer.apple.com/documentation/swiftui/anytransition)

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/ios-transitions 8134
```

An animated update can also change the solid `.fill(Color)` of a retained SwiftUI shape. The preview interpolates the fill and alpha together in Oklab. A new target starts from the onscreen color if the fill is already animating. The same animation scopes and timing curves apply to the fill and the shape's geometry.

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/ios-paint-animation 8160
```

Read the browser's motion preference through `@Environment(\.accessibilityReduceMotion)`. SwiftUI updates when the preference changes, so views can adjust their own movement. Use `.accessibilityHidden(true)` to omit a view from accessibility and keyboard navigation while keeping its drawing and pointer interactions. [Apple accessibility modifiers](https://developer.apple.com/documentation/swiftui/view-accessibility)

`Color(uiColor:)` converts UIKit color components, including opacity. Dynamic UIKit providers receive the browser's light or dark appearance when SwiftUI constructs the color. Construct adaptive colors in the view body so they resolve again when the appearance changes.

Xcode previews preserve `PrivacyInfo.xcprivacy` from the selected app, Swift frameworks, and resource-only bundle targets. Preview builds keep each manifest under its original product name in the exported resources. The importer loads these bundle targets as resources and classifies DocC catalogs as documentation inputs.

Add CSS, JavaScript, JSON, property lists, text, XML, and localized `.strings` variant groups to the target's Copy Bundle Resources phase to read them through Foundation in a preview. Inlay copies JavaScript as data and retains each strings table's `.lproj` directory. Application files are available through `Bundle.main.url(forResource:withExtension:)`. Framework and resource-bundle files retain their product directory inside the guest app bundle.

Use `UIColor(named:)` or `Color("PreviewArt/Background")` with a color set in the app's Xcode asset catalog. Inlay honors group namespaces and light and dark variants. It converts Display P3 components to sRGB for the canvas. UIKit named colors resolve against the active appearance at draw time. Construct a SwiftUI color in the view body to resolve it again after an appearance change. [Apple named color assets](https://developer.apple.com/library/archive/documentation/Xcode/Reference/xcode_ref-Asset_Catalog_Format/Named_Color.html)

Inlay uses the Swift language mode configured for each imported Xcode target or inherited from its project. [Xcode build settings](https://developer.apple.com/documentation/xcode/build-settings-reference)

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/ios-accessibility 8043
```

SwiftUI text and text-labelled controls use font sizes and weights for both layout and drawing. Use `.font` on a view or a container, and `.fontWeight` or `.bold()` for weight. For a named font, add a licensed TTF or OTF file under `Resources/` or to the Xcode app target's Copy Bundle Resources phase. Use the font's PostScript name with `Font.custom` or `Font(UIFont(...))`. For native iOS, register the font in `UIAppFonts`. The preview uses an open-source system face and a Hangul fallback for faces without Korean glyphs. [Apple custom fonts](https://developer.apple.com/documentation/swiftui/applying-custom-fonts-to-text)

SwiftUI text styles, relative custom fonts, and `@ScaledMetric` follow the Dynamic Type size. Use `@Environment(\.dynamicTypeSize)` to read it and `.dynamicTypeSize(_:)` to set or constrain it in a subtree. The preview starts at `.large`. Add `dynamicTypeSize=accessibility2` to a live or exported preview URL to try a larger size. Numeric system fonts and `Font.custom(_:fixedSize:)` keep their point sizes. [Dynamic Type preview](examples/ios-dynamic-type/DynamicTypeApp.swift)

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/ios-fonts 8028
```

SwiftUI previews wrap text at Unicode line breaks and honor scoped `.lineLimit` and ideal-size proposals from `.fixedSize`. Concatenated text preserves the font of each segment and uses one accessible label. See [the text layout preview](examples/ios-text-layout/TextLayoutApp.swift).

Pass a bundled `UIImage(named:)` to SwiftUI with `Image(uiImage:)`. The image retains the catalog's point size and works with `resizable`, `scaledToFit`, and clipping.

Use `UIViewRepresentable` to embed a supported UIKit view hierarchy in SwiftUI. The preview keeps its view and coordinator across updates, passes SwiftUI size proposals to `sizeThatFits`, and calls `dismantleUIView` when the view leaves the hierarchy. UIKit controls can update SwiftUI bindings through their `UIAction` handlers. See [the representable preview](examples/ios-representable/RepresentableApp.swift).

Use `UIViewControllerRepresentable` to host a programmatic controller whose view uses the supported UIKit APIs. The controller and its coordinator persist across updates. The preview applies the SwiftUI frame, calls the controller's layout callbacks, and calls `dismantleUIViewController` when the controller leaves the hierarchy. See [the controller preview](examples/ios-controller-representable/ControllerApp.swift).

A `UIViewRepresentable` can also host `WKWebView.loadHTMLString` with document JavaScript disabled. Inlay renders the document in a sandboxed iframe and supports app-provided document-end scripts, script messages, and link delegate callbacks. The app can use a script message to size the web view inside a SwiftUI scroll view. See [the WebKit preview](examples/ios-webkit/WebKitApp.swift).

`UIScrollView` and `WKWebView.scrollView` report effective `contentOffset` changes through `scrollViewDidScroll`. Use `setContentOffset(_:animated:)` to move the preview, including back to the top of a WebKit document. WebKit clamps requests to the document bounds and reports the offset after the iframe applies the request. [Scrollable WebKit example](examples/ios-webkit-scroll/WebScrollApp.swift)

SwiftUI `AsyncImage` loads PNG and JPEG images from HTTP and HTTPS URLs through the browser and passes the loading, success, or failure phase to the view. Browser HTTP permissions apply to cross-origin requests. The image can use the same sizing and clipping modifiers as bundled images.

Wasm previews support `Network.NWPathMonitor` with an initial `NWPath.status` update and subsequent browser `online` and `offline` updates. Each monitor delivers callbacks asynchronously on its supplied queue through the browser's Swift scheduler and stops delivery when cancelled. `.satisfied` means the browser reports itself online. Offline or unavailable browser state maps to `.unsatisfied`. Internet reachability, interface type, and other path metadata are outside this API's scope.

SwiftUI previews can display in-memory PNG and JPEG images created with `UIImage(data:scale:)` or with an ImageIO thumbnail and `UIImage(cgImage:scale:orientation:)`. The bitmap keeps its logical point size and display orientation when drawn with `Image(uiImage:)` or `UIImageView`. See [the ImageIO preview](examples/ios-imageio/ImageIOApp.swift).

Inlay connects its browser Kingfisher module automatically when an Xcode target links `Kingfisher.framework`, `Kingfisher.xcframework`, or the `Kingfisher` Swift package product. For standalone Swift sources, pass `--static-kingfisher` to `run`, `export`, or `compat`. The module supplies `KFImage` with browser HTTP fetching, image data providers, placeholders, downsampling, display scale, and a processed-image memory cache. It covers still PNG and JPEG images. Native APIs such as Live Photos, disk caching, and UIKit image-view extensions remain outside its scope. [Kingfisher image APIs](https://github.com/onevcat/Kingfisher/wiki/Cheat-Sheet)

Xcode targets that link `UIKitNavigationShim` use Inlay's browser implementation of the controller callbacks for first appearance, removal from a parent, and modal dismissal. Other native frameworks require browser implementations of the APIs used by the app.

For an Xcode preview with Firebase Analytics collection disabled, pass `--without-firebase-analytics` to `run`, `export`, or `compat`. Inlay excludes the native analytics and measurement libraries and provides `Analytics.logEvent` and `Analytics.setAnalyticsCollectionEnabled` as inactive calls. Other Firebase products keep their own compatibility requirements.

Pass `--without-firebase-crashlytics` to disable Crashlytics reporting in an Xcode preview. Inlay excludes the iOS Crashlytics and Firebase Sessions libraries and provides inactive `Crashlytics.crashlytics().setCustomValue` and `record(error:)` calls. This option can be combined with `--without-firebase-analytics`.

### Foundation HTTP requests

Browser previews support HTTP and HTTPS data requests through `URLSession.shared` and sessions created from `.default` or `.ephemeral`. Use `data(from:)`, `data(for:)`, or a completion-handler data task. Requests can carry a method, headers, and a binary `Data` body where Fetch permits one. The session copies its configuration at initialization. Request headers override configured headers with the same name, regardless of case.

When an Xcode app declares `API_BASE_URL` in its `INFOPLIST_FILE`, the browser preview exposes the resolved address through `Bundle.main.object(forInfoDictionaryKey:)`. Inlay uses the selected target's default build configuration and asks Xcode to resolve its build setting references and xcconfig includes. The preview's generated plist contains the API address, which is public when the preview is hosted.

HTTP responses include the final URL, status, and browser-visible headers, including on non-2xx requests. Use `value(forHTTPHeaderField:)` for case-insensitive lookup. Fetch applies browser CORS and credential rules. The default session uses same-origin browser credentials and the browser cache. An ephemeral session uses Fetch's `omit` credentials and `no-store` cache settings.

The request idle timeout restarts on response headers and each received chunk. The resource timeout covers the whole fetch, including the body. Fetch provides no upload progress to restart the idle timer. Previews limit uploaded bodies to 4 MiB and downloaded bodies to 32 MiB. The [URLSession fixture](examples/ios-url-session/NetworkingApp.swift) exercises this subset against a local server in Chrome.

To receive incremental data, create a session with a `URLSessionDataDelegate` and call `dataTask(with:)` and `resume()`. The task has a session-scoped identifier, response, byte counts, and lifecycle state. The session delivers response headers first and waits for the delegate's disposition before reading the body. `.allow` streams bytes in Fetch's chunk order. `.cancel` and explicit task cancellation stop delivery and complete with `URLError.cancelled`. The resource timer continues while a delegate handles an event. The request idle timer runs while waiting for the network. The [delegate fixture](examples/ios-url-session-delegates/DelegateApp.swift) checks delivery, backpressure, and cancellation.

The WASI `OperationQueue` schedules synchronous blocks serially and is shared by notifications and URLSession delegates. It can use a supplied `underlyingQueue` and supports queue suspension and `OperationQueue.current` inside a callback. The single-threaded guest accepts a concurrency setting of one or the default. QoS settings carry no scheduling priority in the browser. The session creates a serial queue when no queue is supplied. Completion-handler tasks deliver their buffered result on that queue.

Fetch controls redirects, TLS, authentication, credentials, and caching. The task's request properties report the submitted request, and the response reports the final URL. In-flight task suspension, authentication and TLS delegate challenges, session invalidation, download and stream task conversion, and Foundation cache APIs are outside this subset. A response disposition that requests download or stream conversion completes with `URLError.unsupportedURL`.

### Foundation notifications

Use `import Foundation` with `NotificationCenter`'s block observers, `post`, and `removeObserver`. A center owns its registrations. Each block receives the original `Notification` with its name, object, and user info. A `nil` registration filter matches any name or sender. Object filters compare reference identity, so use a stable object for filtering. Swift values can be passed as payloads and read from `object` or `userInfo`. Filtered removal follows open-source Foundation and checks supplied names and senders against the token's original registration. Each post sees the registrations present when it starts, and a removed registration skips callbacks that have yet to start. [Swift 6.4.3 Foundation](https://github.com/swiftlang/swift-corelibs-foundation/blob/swift-6.4.3-RELEASE/Sources/Foundation/NSNotification.swift)

Observers with `queue: nil` run synchronously. Explicit queues run inline on the current queue or an available private queue when Dispatch can enter it synchronously. A suspended queue, pending work, or a needed hop to the main executor can defer delivery until a later host turn. Deferred callbacks use the requested queue and respect earlier work and observer removal. The preview supports serial block operations on one browser thread.

`NotificationCenter.publisher(for:object:)` supplies the same payload to Combine subscribers and SwiftUI's `.onReceive`. Each subscription delivers according to its own demand, drops events while demand is zero, and unregisters on cancellation. The Swift 6.4.3 WASI SDK routes typed messages independently of legacy notifications. [Notification preview](examples/ios-notifications)

### Objective-C associations

`import ObjectiveC` provides pointer-sized `Selector` keys and `objc_getAssociatedObject` and `objc_setAssociatedObject` for UIKit `UIResponder` instances, including views, scroll views, and view controllers. Set `nil` to remove one key. Retain policies keep the value alive until replacement, removal, or owner deallocation. The preview implements `.OBJC_ASSOCIATION_ASSIGN` as a zeroing weak reference to a class instance. [Object associations example](examples/uikit-object-associations/AssociationApp.swift)

### Security keychain previews

`import Security` supports `SecItemAdd`, `SecItemCopyMatching`, `SecItemUpdate`, and `SecItemDelete` for `kSecClassGenericPassword`. Add requires `Data` under `kSecValueData`. The pair of `kSecAttrService` and `kSecAttrAccount` identifies an item. Omitted service or account values default to empty strings on add and act as wildcards in a search. Adding an existing pair or updating into a duplicate returns `errSecDuplicateItem`. A search without matches returns `errSecItemNotFound`. [Apple Generic Password items](https://developer.apple.com/documentation/security/ksecclassgenericpassword)

Copying defaults to one match and returns `Data` through an `AnyObject?` result when `kSecReturnData` is `true`. Combining `kSecReturnData` with `kSecMatchLimitAll` returns `errSecParam`. Add also accepts `kSecReturnData`. Update and delete default to all matches and accept `kSecMatchLimitOne` to act on a single match. [Apple keychain item queries](https://developer.apple.com/documentation/security/search-attribute-keys-and-values)

On Apple platforms, Swift bridges the caller's `[String: Any]` query to Core Foundation. In the WASI guest, `Security.CFDictionary` is a Swift-only alias for `[String: Any]`, and the `kSec*` keys and values used as strings are Swift `String`s. With `import Foundation` and `import Security`, the same unqualified `query as CFDictionary` works on both platforms. WASI code that also explicitly imports `CoreFoundation` must qualify the alias as `Security.CFDictionary` when calling the preview subset. APIs that require `CoreFoundation.CFDictionary` still require the actual Core Foundation type.

Each browser preview keeps its items in the current Wasm instance's memory. Reloading or opening another preview starts with an empty store. Live and exported previews use the same lifetime. The store has no browser storage, file, or host keychain integration. Use fixture data for browser previews. `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` is accepted as item metadata. Device lock state, access control, access groups, synchronization, and hardware-backed policies are outside this subset. Unsupported query options and invalid types return `errSecParam`.

The fixture uses the same Swift source on the iOS SDK and in Inlay. [Keychain fixture](examples/ios-security/KeychainApp.swift)

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/ios-security
```

Open <http://127.0.0.1:8000/?app=ios> to try it.

### Swift logging

The WASI preview routes `import os` and `import OSLog` Logger messages to the browser console. The guest redacts private and sensitive interpolation before sending a record to the host.

### Dispatch in Swift previews

Use `import Dispatch` in app and library sources. The WASI preview runs queue callbacks through the same host scheduler and main-executor context used by Swift tasks.

| API | WASI behavior |
| --- | --- |
| `DispatchQueue.async` | Serial queues and the main queue run submitted callbacks in FIFO order. Direct calls to `DispatchQueue.main.async` retain Swift's MainActor inference. Queues targeting the main queue also run on its executor. |
| Target queues and queue identity | A target runs its children's callbacks alongside its own. `dispatchPrecondition` recognizes the originating queue and its target chain. Static `getSpecific` looks up the key along that chain, starting at the originating queue. Targets can be set in the initializer or before activating an initially inactive queue. |
| Concurrent and global queues | Callbacks run to completion on the guest's single thread. Custom concurrent queues accept barrier submissions. QoS arguments do not change browser scheduling priority. |
| `DispatchTime`, `asyncAfter`, and `DispatchWorkItem` | Deadlines use the WASI monotonic clock. The host makes delayed work eligible at its deadline. Cancellation skips a work item's body if it has yet to start. The scheduled attempt still completes and sends notifications, including for cancelled items. |
| `DispatchGroup`, `DispatchSemaphore`, and waits | Group notifications run on the requested queue. Completed waits and uncontended semaphore waits return immediately. A poll with an expired deadline can return `.timedOut`. A call that would block the guest traps with a diagnostic. |
| `DispatchQueue.sync` | Synchronous work can run inline on an available non-main queue. Submissions that would need to wait for the main queue, an inactive queue, or a busy private queue in the target chain trap. |

Host timer resolution, browser throttling, and work already running can delay callbacks. WASI previews do not implement wall-clock deadlines, Dispatch sources, I/O, dispatch data, queue suspension, or Objective-C autorelease pools. `URLSessionTask`, `CachedURLResponse`, and `OperationQueue` are outside the Dispatch module's scope.

The same [Dispatch fixture](examples/ios-dispatch/DispatchApp.swift) type-checks with the Apple iOS SDK and runs in Inlay's live and exported previews.

### SwiftData

On macOS, use an Xcode that supplies `SwiftDataMacros` and `FoundationMacros` to compile `@Model` and `#Predicate` for WASI. Inlay uses the plugins and host server from the same selected Xcode. Run `inlay run examples/ios-swiftdata` to try the [inventory preview](examples/ios-swiftdata/Inventory.swift).

Define final `@Model` classes with scalar fields, optional scalar fields, and `@Transient` properties. The store supports Boolean and numeric values, strings, dates, UUIDs, URLs, and data. Create a `ModelContainer` for your model types or a `Schema`, and use `ModelContext(container)` for inserts, property changes, deletes, and fetches with Foundation predicates and sort descriptors. The default configuration saves rows and their identifiers across browser reloads. Pass `ModelConfiguration(isStoredInMemoryOnly: true)` for an isolated store that starts empty in each container and disappears on reload. The [persistence example](examples/ios-swiftdata-persistence/PersistenceApp.swift) uses both the default and named browser stores.

Each context has its own model instances. Repeated fetches keep model identity and refresh committed fields while preserving local edits. Fetches include pending changes by default. Set `FetchDescriptor.includePendingChanges` to `false` to filter and sort against saved values. A failed `save()` preserves the committed rows and leaves the changes pending. `rollback()` discards pending inserts and deletes and restores committed fields.

Browser stores use `localStorage` in the current browser profile and origin (scheme, host, and port), subject to browser storage partitioning and site-data settings. Within an origin, a build uses the canonical source path and selected target to identify the app. Rebuilding or exporting the same input on the same origin reuses its stores. Moving the source, choosing another target, or changing the origin selects different storage. Each app can use separate stores by configuration name, or by the explicit configuration URL when supplied. A URL selects a browser store key and performs no file I/O.

Each store holds up to 1 MiB of UTF-8 snapshot data, subject to the browser's shared origin quota. Encoded store keys are limited to 4 KiB. Browser storage requires a secure context with Web Locks and access to `localStorage`. The first open preview holds the app's write lock. Other tabs can fetch committed rows, and must reopen after the writer closes to save. The CLI's `compat` check uses a fresh process-local store each time. [Web Locks](https://developer.mozilla.org/en-US/docs/Web/API/Web_Locks_API) · [Web Storage](https://html.spec.whatwg.org/multipage/webstorage.html)

The preview supports one configuration per container and requires stored entity names, property names, and property types to match the saved schema. Unavailable storage, corruption, schema or format version changes, writer conflicts, and quota failures surface as errors. The browser format is specific to Inlay and has no migration or native SwiftData store interchange. Relationships, collections, schema annotations such as `@Attribute` and `@Relationship`, inheritance, CloudKit, and autosave are outside this preview API. Observation tracks direct model property access and writes. Fetch and rollback refresh model values without publishing changes.

Use `.modelContainer(_:)` or `.modelContainer(for:inMemory:)` on a SwiftUI view or window group to share a model context. `@Environment(\.modelContext)` exposes that context, and `@Query` supports fetch descriptors, predicates, and sorting. The query reflects inserted, edited, and deleted models as the preview refreshes. Call `save()` explicitly to persist changes. [SwiftData query preview](examples/ios-swiftdata-query/QueryApp.swift)

### UIKit

`UIImage(named:)` loads a bundled image for `UIImageView`. Image views use the image's intrinsic size in Auto Layout and honor `contentMode` and `clipsToBounds`. See [the UIKit image preview](examples/uikit-images/ImagesApp.swift).

In the [guest list quickstart](#uikit-guest-list-quickstart), click **Use compact width** to change the width constraint on **Add guest**. The sample uses `UILabel`, `UITextField`, `UISwitch`, and `UIButton` with Auto Layout and `UIAction` handlers. Its source type-checks against the Apple iOS SDK with an iOS 14 deployment target.

Use a Swift `@main UIApplicationDelegate`. The delegate can show a window directly or supply a `UIWindowSceneDelegate` through `UISceneConfiguration.delegateClass`. The window has one root `UIViewController`. Inlay sends its view frames and controls to the same Rust renderer used by SwiftUI. [Apple UIKit scene delegate](https://developer.apple.com/documentation/uikit/uiwindowscenedelegate)


Custom containers can use `addChild(_:)`, attach the child's view, and call `didMove(toParent:)`. The preview delivers appearance callbacks for window roots, their mounted children, and controllers hosted by `UIViewControllerRepresentable`. Present a full-screen controller or a sheet with `present(_:animated:completion:)` and close it with `dismiss(animated:completion:)`. The browser applies the transition on the next render and invokes completion after the appearance callbacks. The [lifecycle example](examples/uikit-controller-lifecycle/LifecycleApp.swift) exercises containment and both presentation styles.

Use `UINavigationController(rootViewController:)` to push and pop programmatic UIKit screens. The preview preserves stack entries, forwards appearance callbacks, and draws the navigation title and back button. Run `inlay run examples/uikit-navigation-controller` to try [the navigation example](examples/uikit-navigation-controller/NavigationApp.swift).

Assign a `UISearchController` to `navigationItem.searchController`. Pass `nil` to filter the current table or collection in place, or pass a `UIViewController` to supply a separate results screen. Set `searchBar.placeholder`, assign a `UISearchResultsUpdating` object, and read `searchBar.text` in `updateSearchResults(for:)`. The preview calls the updater on focus and text changes, including programmatic edits. It also calls the updater on programmatic activation of a separate results screen. Run `inlay run examples/uikit-search-controller` and select **Open separate search** to try both paths in [the same-source iOS and browser example](examples/uikit-search-controller/SearchApp.swift).

Focusing the field or setting `isActive = true` activates separate search. Programmatic activation leaves browser keyboard focus where it is. Set `searchBar.isEnabled` to control user editing. The search controller contains the results controller and forwards appearance callbacks while its presentation is mounted. With `automaticallyShowsSearchResultsController` enabled, a nonempty query shows the results during active search. Disabling automatic visibility preserves its current value, and assigning `showsSearchResultsController` switches to manual visibility. A visibility change during active search hides or reveals the same mounted controller without another appearance transition.

Visible results occupy the navigation content area and receive its pointer and keyboard input. While active with results hidden, the underlying content is available unless `obscuresBackgroundDuringPresentation` is enabled, which dims it and disables its controls. **Cancel** or setting `isActive = false` on a separate search clears the query, releases focus, and restores the original content and controls. A pushed screen covers search. Back restores the query, results visibility, and editing focus if the field was focused when the screen was pushed. The in-place search path leaves its screen interactive throughout.

The browser pins the field below the active navigation title regardless of `hidesSearchBarWhenScrolling`. Search presentation uses that navigation controller's content bounds. The preview uses browser text editing and an immediate transition. Native presentation contexts, navigation bar transitions, scope bars, and search suggestion menus are outside this preview's search support. The preview updater protocol is class-bound, and native UIKit also requires `NSObjectProtocol`.

Use `UITabBarController` and titled `UITabBarItem` values to switch between UIKit controllers. The preview draws a text tab bar and keeps each controller and its state across selection changes. Run `inlay run examples/uikit-tab-bar-controller` to try [the tab example](examples/uikit-tab-bar-controller/TabsApp.swift).

Import SwiftUI and use `UIHostingController(rootView:)` for a UIKit child, a presented controller, or the window's root controller. Assign `rootView` to update the hosted content in place and use `sizeThatFits(in:)` to measure it before setting the UIKit frame. Hosted SwiftUI controls use the preview's pointer, keyboard, and accessibility support. See the [UIKit hosting example](examples/uikit-hosting-controller/README.md).

Set `UIScrollView.contentSize` to make a programmatic UIKit view scroll. The browser reports offsets through `contentOffset`, and `setContentOffset(_:animated:)` applies the requested position immediately. [Nested UIKit scroll example](examples/uikit-scroll/ScrollApp.swift)

Use a plain `UITableView` with a `UITableViewDataSource` and fixed `rowHeight`. The preview requests and reuses cells as rows enter the viewport. Use `UITableViewDelegate` to handle selection and `reloadData()` after replacing the data. It also supports `scrollToRow(at:at:animated:)`. Run `inlay run examples/uikit-table-view` to try [the table preview](examples/uikit-table-view/TableApp.swift).

Use `tableHeaderView` and `tableFooterView` for content before and after the rows. A plain table supports section titles from its data source, custom section views from its delegate, and the reusable `UITableViewHeaderFooterView` class. Section headers and footers stay visible while their section scrolls. Run `inlay run examples/uikit-table-sections` to try the example.

Choose `UITableView.Style.grouped` or `.insetGrouped` for settings-style tables. Grouped headers and footers scroll with their sections. Inset groups use rounded row backgrounds, and automatic row heights fit their inset content width. Run `inlay run examples/uikit-grouped-tables` to compare both styles and jump between sections.

Use `UICollectionViewFlowLayout` with fixed item size, section insets, and horizontal or vertical scrolling. `UICollectionView` requests and reuses visible items through its data source, supports item selection, and can scroll to an index path. Run `inlay run examples/uikit-collection-view` to try [the grid example](examples/uikit-collection-view/CollectionApp.swift).

Set `estimatedItemSize` or `UICollectionViewFlowLayout.automaticSize` for self-sizing Flow Layout. Visible cells can fit content-view Auto Layout constraints or override `preferredLayoutAttributesFitting(_:)`. Flow Layout uses the results to wrap rows or columns and keeps estimated sizes for items that have not been measured yet. Run `inlay run examples/uikit-flow-self-sizing` to try both scroll directions and reflow after changing a card's size.

Use `UICollectionViewCompositionalLayout` with a section or section provider, nested horizontal and vertical groups, fractional or absolute dimensions, insets, and spacing. Items use the same on-demand reuse and index-path scrolling as flow layout. Run `inlay run examples/uikit-compositional-layout` to try [the adaptive collection example](examples/uikit-compositional-layout/LayoutApp.swift).

Use `UICollectionViewCompositionalLayout.list(using:)` for a vertical collection of lists, or `NSCollectionLayoutSection.list(using:layoutEnvironment:)` to mix list styles with other sections. `UICollectionLayoutListConfiguration` supports `.plain`, `.grouped`, and `.insetGrouped` with estimated rows that fit their content at a minimum height of 44 points. Grouped sections have vertical spacing, and inset-grouped sections add horizontal insets and rounded row backgrounds. Set `backgroundColor`, toggle separators between list cells with `showsSeparators`, or supply supplementary headers and footers through the collection data source. Plain supplementary headers pin while their section scrolls. `headerTopPadding` adjusts spacing above a supplementary header.

Assign `.disclosureIndicator()` and `.checkmark()` to `UICollectionViewListCell.accessories`. Both support tint, hidden state, reserved layout width, and visibility based on `UICollectionView.isEditing`. Visible accessories take space from the content view during fitting and layout. Their trailing area responds to the same selection tap as the rest of the row. Run `inlay run examples/uikit-collection-list-accessories 9017` to try the shared UIKit fixture.

Set `leadingSwipeActionsConfigurationProvider` and `trailingSwipeActionsConfigurationProvider` on a collection list configuration to reveal contextual actions for each index path. The actions support full-swipe policies, effective layout direction, and a keyboard-accessible disclosure. Run `inlay run examples/uikit-collection-swipes` to flag or delete items in an inset list beside a regular compositional section.

The list preview uses left-to-right accessory placement and approximate system metrics and glyphs. It supports separator visibility at the section level. Sidebar appearances, first-item headers, custom separator configurations and handlers, content-hugging headers, and other accessory types are outside this subset.

Use section `boundarySupplementaryItems` in a compositional layout for reusable headers and footers. They support alignment at the leading or trailing end of the scroll axis, offsets, and pinning to the viewport. Flow layouts support header and footer reference sizes, including delegate overrides, and pinning. Supply views through the collection data source or a diffable `supplementaryViewProvider`. Run `inlay run examples/uikit-collection-sections` to try both layouts.

Use `UICollectionViewCompositionalLayoutConfiguration.boundarySupplementaryItems` for views at the ends of the entire collection. Estimated section and collection boundaries can fit Auto Layout constraints, `sizeThatFits`, or a view's `preferredLayoutAttributesFitting` override. The preview measures registered views in the viewport and reflows the surrounding items. Run `inlay run examples/uikit-global-collection-boundaries` to expand a global header, narrow a multiline section header, and scroll to the fitted footer.

Set a compositional section's `orthogonalScrollingBehavior` to scroll it across the main scroll axis. The preview keeps each section's offset as it enters or leaves the viewport. It supports continuous scrolling, stopping at group boundaries, paging by viewport or group, and centered group paging. Paging settles at the nearest stop after the browser scroll ends. Run `inlay run examples/uikit-orthogonal-sections` to try independent horizontal sections in a vertical collection.

Set a table's `rowHeight` to `UITableView.automaticDimension` and supply an `estimatedRowHeight` for offscreen rows. The preview measures visible content, including multiline list labels, Auto Layout constraints inside the cell's content view, and hosted SwiftUI content. A vertically scrolling compositional layout can also use estimated heights on an item and its group. This includes horizontal groups of cells and single-item vertical groups. Group estimates remain the fallback for other arrangements. Run `inlay run examples/uikit-self-sizing` to expand hosted content, change the available width, and scroll to a measured card.

Attach reusable badges to individual compositional layout items with `NSCollectionLayoutSupplementaryItem` and `NSCollectionLayoutAnchor`. Badges can use absolute or fractional anchor offsets, including offsets outside the cell. Run `inlay run examples/uikit-collection-item-badges` to try the item-scrolling and offscreen-attribute example.

Use `performBatchUpdates(_:completion:)` on a table or collection view to group row, item, and section inserts, deletes, moves, and reloads. Change the backing data inside the update block. Deletes, reloads, and move sources use the original indices. Inserts and move destinations use the final indices. Tables also support nested `beginUpdates()` and `endUpdates()`. The preview keeps surviving visible cells and remaps selection. In a reloaded section, selection follows the original row or item number when that position still exists.

Use `NSDiffableDataSourceSnapshot` to update a table or collection by identifier. With `animatingDifferences: true`, the preview moves retained visible cells and fades arriving and departing cells. Reload markers refresh affected content. With `false` or `applySnapshotUsingReloadData`, the preview applies the snapshot immediately. Selection follows the item identifier in either mode. Use `NSDiffableDataSourceSectionSnapshot` to animate updates to the visible branches of a collection outline. Applying a flat snapshot preserves hierarchy for sections with the same visible items.

For table reordering, enable editing, set `showsReorderControl` on movable cells, and update the data model in `tableView(_:moveRowAt:to:)`. The preview honors the data source's move approval and the delegate's destination. Collections support the interactive movement methods with an app gesture, or `.reorder()` accessories in a list with a conventional data source or flat diffable reordering handlers. Drag near the viewport edge to scroll, or activate a reorder handle with the keyboard to find the earlier and later actions. An item in an orthogonally scrolling section stays in that section when reordered, and dragging near its edge scrolls that section. Run `inlay run examples/uikit-list-reordering` to try the editing handles and a long-press grid, or choose **Edit lane** in the orthogonal sections example.

The preview uses a shared fade for UIKit row animation styles. A table batch using only `.none` updates immediately. The browser’s reduced-motion setting also makes list updates immediate. Visible animated completions and async snapshot calls wait for the browser renderer to settle its current layout and transitions. Updates without visible motion complete on commit. A superseded animated batch reports `false` when the renderer next settles. Conflicting indices, count mismatches, and item edits in inserted, removed, or reloaded sections fall back to a data reload and report `false`. Interactive drag and drop batches and custom UIKit layout animations are outside this preview's support.

Use `reconfigureRows(at:)`, `reconfigureItems(at:)`, or `NSDiffableDataSourceSnapshot.reconfigureItems(_:)` to refresh content without replacing the visible cell. The provider dequeues its existing instance, so selection and hosted SwiftUI state stay in place while the row is measured again. Run `inlay run examples/uikit-list-reconfigure` to update a table row and move and update a diffable collection item.

Run `inlay run examples/uikit-batch-diffable-animations 9019` and open <http://127.0.0.1:9019/?app=ios&width=480&height=610> to try the [batch and snapshot fixture](examples/uikit-batch-diffable-animations/ListUpdatesApp.swift). The [flat snapshot example](examples/uikit-diffable-data-source/DiffableApp.swift) and the [collection outline example](examples/uikit-diffable-section-snapshots/OutlineApp.swift) also demonstrate immediate updates.

Set a table's `semanticContentAttribute` to `.forceRightToLeft` to mirror the physical edges for leading and trailing swipe actions. The preview's default direction is left to right. Try the direction toggle in the [table swipe example](examples/uikit-table-swipe-actions/TableSwipeApp.swift).

Assign `UIListContentConfiguration` for text, secondary text, and images, or use `UIHostingConfiguration` for interactive SwiftUI content in a UIKit cell. The preview also supports collection cell registrations and configured dequeue. Run `inlay run examples/uikit-cell-configuration` to try [the cell example](examples/uikit-cell-configuration/CellApp.swift).

Attach `UIDragInteraction` and `UIDropInteraction` to UIKit views to copy or move items within the same preview hierarchy. Hold the source, then drag to a view whose delegate accepts the session. The local item provider can carry text, URLs, registered data representations, and an item's `localObject`. Try `inlay run examples/uikit-view-drop` for copy, move, and rejected destinations. The transfer stays inside the running app preview.

Set `dragDelegate` and `dropDelegate` on a table or collection view to use UIKit's list-specific drag and drop callbacks. The drop coordinator exposes the proposed destination and the source path for items from the same list. For an existing table or collection app, make the data and view updates in its `performDropWith` callback. Try `inlay run examples/uikit-list-drag-drop` for transfers between the two list types. This subset supports drops into existing rows and items and insertion through batch updates. UIKit placeholder contexts and native drag-preview animations remain outside this subset.

Auto Layout supports position and dimension anchors, equalities and inequalities, multipliers, priorities, and intrinsic sizes for the supported controls. Set `translatesAutoresizingMaskIntoConstraints` to `false` on views placed by constraints. The preview preserves explicit frames on other views. Its safe area matches the viewport. Required conflicts report the constraint's `identifier` when present. [Apple NSLayoutAnchor](https://developer.apple.com/documentation/uikit/nslayoutanchor) · [Apple constraint priorities](https://developer.apple.com/documentation/uikit/nslayoutconstraint/priority)

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/uikit-stack 8003
```

Open <http://127.0.0.1:8003/?app=ios>. **Add item** and **Remove item** change the arranged subviews. **Switch axis** is a button inside the stack that changes the layout between horizontal and vertical. `UIStackView` supports fixed spacing and `.fill` alignment and distribution. Use `removeArrangedSubview(_:)` to stop arranging a view, and `removeFromSuperview()` to remove it from the screen. [Apple UIStackView](https://developer.apple.com/documentation/uikit/uistackview)

For programmatic button handlers, use `addAction(_:for:)` with a `UIAction`. The selector-based `addTarget(_:action:for:)` fixture passes Apple SDK type-checking and fails at Wasm compilation. See the [target–action fixtures and reproduction steps](examples/uikit-target-action/README.md).

UIKit previews can attach tap, long-press, pan, swipe, pinch, and rotation recognizers with `addGestureRecognizer(_:)`. In the Wasm build, register a closure-backed `UIAction` with `addAction(_:)`. The example registers the same handler with a selector on native iOS. Tap, hold, pan, and swipe use one pointer, and pinch and rotate use two touch points. [UIKit gesture example](examples/uikit-gestures/GesturesApp.swift)

UIKit views support the QuartzCore layer properties `cornerRadius`, `cornerCurve`, `borderWidth`, `borderColor`, and `masksToBounds`. Borders draw inside the view and above its subviews. Set `masksToBounds` or `clipsToBounds` to clip UIKit content drawn on the canvas at the rounded corners. [Apple CALayer corner radius](https://developer.apple.com/documentation/quartzcore/calayer/cornerradius) · [Apple CALayer border width](https://developer.apple.com/documentation/quartzcore/calayer/borderwidth)

### SwiftUI rendering and appearance

The WASI SwiftUI renderer supports custom MainActor view modifiers, observable models and typed environment values. Asynchronous actions retain the environment and dismissal lifetime of the presenting view.

Stacks preserve point spacing through transparent tuple and ForEach content. Dividers follow their stack axis and paint a single device pixel. Shape hit testing, accessibility grouping and template image tint use the same laid-out view tree as the browser renderer.

`Image(systemName:)` and `Label(_:systemImage:)` use Inlay's bundled `chevron.right`, `heart`, and `heart.fill` icons. Symbols follow `.font` and `.imageScale`, and use `.foregroundStyle` or `.foregroundColor` for tint. Use `.resizable()` with a frame to set explicit dimensions. Unknown names display a circled question mark with the same sizing and tint rules. A `Label` keeps its title as its accessible name, including when the icon falls back. Both `inlay run` and `inlay export` bundle the assets. Try `inlay run examples/ios-system-symbols` for the [trail guide preview](examples/ios-system-symbols/SystemSymbolsApp.swift).

Xcode app, framework and resource bundle catalogs retain their image variants, colors and fonts. UIKit UIImage and SwiftUI Image select the matching variant for the browser display scale.

### UIKit controls and presented content

The preview supports UISlider interaction, UIImageView bundled GIF playback, and UIKit controller containment. SwiftUI and UIKit sheets keep their presenter visible and preserve presentation identity across supported detent changes.

### Static UIKit storyboard

Generate a Swift app from the standalone storyboard, then pass that file to the preview CLI. Rerun both commands after editing the storyboard.

```sh
python3 scripts/prepare_storyboard.py examples/uikit-storyboard/Main.storyboard examples/uikit-storyboard/.build/StoryboardApp.swift
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- run examples/uikit-storyboard/.build/StoryboardApp.swift 8004
```

Open <http://127.0.0.1:8004/?app=ios>. The heading sits above a blue nested view containing a 26-point semibold **Open studio** label and **Today at 10:00**. In the 320 × 420 preview, the blue view starts at (24, 72) and measures 272 × 104.

The importer handles one initial `UIViewController` with `UIView` and single-line `UILabel` subviews, explicit frames, sRGB colors, system font sizes and weights, and positional and size constraints. It supports safe-area anchors, priorities, and numeric dimension multipliers. Unsupported features such as custom classes, outlets, actions, and segues stop preparation with a diagnostic naming the storyboard element or connection.

## Embed a UIKit preview

An exported preview stays interactive inside its host page. This screenshot shows a SwiftUI trail card in a sample article after clicking **Save trail**.

![A sample article with a live Inlay trail card embedded next to the route description](docs/images/inlay-embed.png)

With the same toolchain as `run`, export the guest list to a new or empty directory of your choice.

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- \
  export examples/uikit-guests ./dist/guest-list
```

Upload the entire export directory to your static host and point the blog's iframe at its hosted `index.html`. Keep the JavaScript, CSS, and `pkg/` tree together with that page. The `pkg/` tree includes the OFL notices for fonts embedded in Wasm. The preview loads the app automatically. Relative asset URLs let you serve it at a nested path such as `/demos/uikit/guest-list/`.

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

## Preview build storage

Git worktrees of the same repository share the Rust Wasm build cache under `pilotclaw/wasm-target` in the Git common directory. When you switch worktrees, Inlay rebuilds its own crates and reuses compiled dependencies. With `CARGO_TARGET_DIR` set, Inlay uses its `pilotclaw-wasm` subdirectory instead.

The preview CLI prepares the pinned SwiftOpenUI dependency and applies the patches in `ios/patches` in filename order. It caches the result under `ios/.build`. For a direct SwiftPM build, set `PILOTCLAW_SWIFTOPENUI_PATH` to the path printed by `python3 scripts/prepare_swift_open_ui.py`.

Local Rust builds keep source line information for stack traces and disable incremental artifacts. Swift compiler intermediates are removed after the app's Wasm is produced. `inlay run` keeps only the files served by the preview until the server stops. `inlay export` keeps the requested standalone output.

## Check app compatibility

```sh
cargo run --locked --manifest-path engine/Cargo.toml --bin inlay -- compat examples/uikit-guests --json
```

`compat` compiles the app for Wasm, mounts its first screen, and runs Rust layout on the resulting view tree. The first-screen check and the browser each allow up to four feedback passes to resolve geometry readers and UIKit view proposals. Compile diagnostics refer to the original source paths. `--json` reports the result and the stage (`source`, `swift-build`, or `first-screen`). A failed check exits with status 1. Views reached only through later interactions are checked when they render in the preview.

The [Apple framework compatibility baseline](examples/apple-framework-compat/README.md) compares Apple SDK type-checking with `compat --json` for Foundation, CoreGraphics, and Combine.

## Browser smoke tests

Run this command from the repository root with the preview toolchain on `PATH`, Node.js 20 or newer, and Google Chrome with WebGPU available in headless mode.

```sh
npm --prefix tests/browser ci && npm --prefix tests/browser test
```

The suite starts the SwiftUI checklist and UIKit guest list with `inlay run` on ports 8010 and 8011, which must be free. It checks summary visibility and retained checklist state, guest form submission, and the Add guest button's width change. Startup failures, timeouts, and failed assertions exit nonzero and report the example and failing step.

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
- **Text.** Single-line labels and controls share Rustybuzz shaping across canvas rendering, SwiftUI measurement, and UIKit intrinsic sizing. SwiftUI uses Atkinson Hyperlegible Next for its system face, existing UIKit labels use Atkinson Hyperlegible, and a Noto Sans KR subset covers Hangul. Both iOS examples include the same mixed-script label with a combining mark. [Bundled fonts](engine/assets/README.md)

## Backlog

- Broader UIKit storyboard, Objective-C selector, layout, and view support.
- Broader Xcode project support and compatibility for other Apple frameworks.
- Android Kotlin/Compose support.
