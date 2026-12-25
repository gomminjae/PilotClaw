#[cfg(target_arch = "wasm32")]
fn main() {}

#[cfg(not(target_arch = "wasm32"))]
fn main() -> std::process::ExitCode {
    match cli::run() {
        Ok(code) => code,
        Err(error) => {
            eprintln!("{error}");
            std::process::ExitCode::FAILURE
        }
    }
}

#[cfg(not(target_arch = "wasm32"))]
mod cli {
    #[cfg(target_os = "macos")]
    mod apple_host_macros;
    #[cfg(target_os = "macos")]
    mod asset_catalog;
    mod distribution;
    #[cfg(target_os = "macos")]
    mod xcode;

    use distribution::swift_command;
    use pilotclaw_engine::{Scene, raster};
    use pilotclaw_layout::text::FontResources;
    use serde::{Deserialize, Serialize};
    use serde_json::{Value, json};
    use sha2::{Digest, Sha256};
    use std::collections::{BTreeMap, BTreeSet};
    use std::env;
    use std::error::Error;
    use std::fs;
    use std::io::{BufRead, BufReader, Write};
    use std::path::{Path, PathBuf};
    use std::process::{self, Command, ExitCode, Output, Stdio};
    use std::sync::atomic::{AtomicU64, Ordering};
    use std::time::{SystemTime, UNIX_EPOCH};

    type Result<T> = std::result::Result<T, Box<dyn Error>>;

    const SDK: &str = "swift-6.4.3-RELEASE_wasm";
    const APP_BUNDLE: &str = "App.app";
    const CARGO: &str = env!("CARGO");
    const USAGE: &str = "Usage: inlay <run|build> <source> [port] [--target <name>]\n       inlay compat <source> [--json] [--target <name>]\n       inlay export <source> <output directory> [--target <name>] [--json]\n       inlay targets <Xcode project or workspace>\n       inlay studio [--port <port>] [--output <directory>] [--base-url <https://host/path/> | --pages <owner/repo>] [--no-open]\n       inlay setup\n       inlay --version\n\nUse --static-kingfisher to select Inlay's SwiftUI still-image compatibility module.\nUse --without-firebase-analytics to disable Firebase Analytics in an Xcode preview.\nUse --without-firebase-crashlytics to disable Firebase Crashlytics in an Xcode preview.\nSource can be a Swift file, app directory, SwiftPM package, or .xcodeproj/.xcworkspace (macOS, requires --target).";
    const SERVE_PREVIEW: &str = r#"
import os
import runpy
import shutil
import signal
import sys
import threading

directory, port = sys.argv[1:3]

def stop(_signal, _frame):
    raise SystemExit(0)

def stop_when_parent_exits():
    os.read(0, 1)
    signal.raise_signal(signal.SIGTERM)

try:
    signal.signal(signal.SIGTERM, stop)
    threading.Thread(target=stop_when_parent_exits, daemon=True).start()
    sys.argv = ["http.server", "--bind", "127.0.0.1", "--directory", directory, port]
    runpy.run_module("http.server", run_name="__main__")
finally:
    shutil.rmtree(directory, ignore_errors=True)
"#;
    const PROBE: &str = include_str!("cli/first-screen.mjs");

    #[derive(Deserialize)]
    struct Manifest {
        targets: Vec<Target>,
    }

    #[derive(Deserialize)]
    struct Target {
        name: String,
        #[serde(rename = "type")]
        kind: String,
        path: Option<PathBuf>,
        sources: Option<Vec<PathBuf>>,
        #[serde(default)]
        exclude: Vec<PathBuf>,
        #[serde(default)]
        dependencies: Vec<Value>,
        #[serde(default)]
        resources: Vec<Value>,
    }

    struct Sources {
        root: PathBuf,
        app: SwiftModule,
        target_name: Option<String>,
        libraries: Vec<SwiftModule>,
        #[cfg(target_os = "macos")]
        c_libraries: Vec<xcode::CLibrary>,
        browser_modules: BTreeSet<BrowserModule>,
        #[cfg(target_os = "macos")]
        host_tools: Vec<xcode::HostTool>,
        #[cfg(target_os = "macos")]
        catalogs: Option<BTreeMap<PathBuf, Vec<PathBuf>>>,
        #[cfg(target_os = "macos")]
        font_paths: Option<Vec<PathBuf>>,
        #[cfg(target_os = "macos")]
        skipped_sdk_links: Vec<String>,
        api_info_plist: Option<Vec<u8>>,
        privacy_manifests: BTreeMap<PathBuf, PathBuf>,
        bundle_files: BTreeMap<PathBuf, PathBuf>,
    }

    struct SwiftModule {
        name: String,
        paths: Vec<PathBuf>,
        dependencies: Vec<String>,
        language_mode: SwiftLanguageMode,
        #[cfg(target_os = "macos")]
        macro_plugins: Vec<xcode::MacroPlugin>,
    }

    #[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
    enum BrowserModule {
        Kingfisher,
        #[cfg(target_os = "macos")]
        UIKitNavigationShim,
        #[cfg(target_os = "macos")]
        DisabledFirebaseAnalytics,
        #[cfg(target_os = "macos")]
        DisabledFirebaseCrashlytics,
    }

    #[derive(Clone, Copy, Default)]
    struct XcodePreviewOptions {
        without_firebase_analytics: bool,
        without_firebase_crashlytics: bool,
    }

    impl BrowserModule {
        fn name(self) -> &'static str {
            match self {
                Self::Kingfisher => "Kingfisher",
                #[cfg(target_os = "macos")]
                Self::UIKitNavigationShim => "UIKitNavigationShim",
                #[cfg(target_os = "macos")]
                Self::DisabledFirebaseAnalytics => "FirebaseAnalytics",
                #[cfg(target_os = "macos")]
                Self::DisabledFirebaseCrashlytics => "FirebaseCrashlytics",
            }
        }

        #[cfg(target_os = "macos")]
        fn for_name(name: &str) -> Option<Self> {
            match name {
                "Kingfisher" => Some(Self::Kingfisher),
                "UIKitNavigationShim" => Some(Self::UIKitNavigationShim),
                _ => None,
            }
        }

        fn facade(self) -> (Option<&'static str>, &'static str) {
            match self {
                Self::Kingfisher => (
                    Some("Kingfisher"),
                    "@_exported import PilotClawStaticKingfisher\n",
                ),
                #[cfg(target_os = "macos")]
                Self::UIKitNavigationShim => (Some("UIKit"), "@_exported import UIKit\n"),
                #[cfg(target_os = "macos")]
                Self::DisabledFirebaseAnalytics => (
                    None,
                    include_str!("cli/xcode/DisabledFirebaseAnalytics.swift"),
                ),
                #[cfg(target_os = "macos")]
                Self::DisabledFirebaseCrashlytics => (
                    None,
                    include_str!("cli/xcode/DisabledFirebaseCrashlytics.swift"),
                ),
            }
        }
    }

    #[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
    enum SwiftLanguageMode {
        V4,
        V4_2,
        V5,
        #[default]
        V6,
    }

    impl SwiftLanguageMode {
        fn manifest_value(self) -> &'static str {
            match self {
                Self::V4 => ".v4",
                Self::V4_2 => ".v4_2",
                Self::V5 => ".v5",
                Self::V6 => ".v6",
            }
        }
    }

    impl SwiftModule {
        fn standalone(paths: Vec<PathBuf>) -> Self {
            Self {
                name: "PilotClawApp".into(),
                paths,
                dependencies: Vec::new(),
                language_mode: SwiftLanguageMode::default(),
                #[cfg(target_os = "macos")]
                macro_plugins: Vec::new(),
            }
        }
    }

    #[derive(Default)]
    struct StagedAssets {
        resources: raster::ImageResources,
        manifest: Vec<PublishedImage>,
        template_images: BTreeSet<String>,
        colors: BTreeMap<PathBuf, BTreeMap<String, NamedColor>>,
    }

    fn image_prefix(bundle: &Path) -> String {
        if bundle.as_os_str().is_empty() {
            "Resources/".into()
        } else {
            format!("pilotclaw:bundle/{}/", bundle.display())
        }
    }

    impl StagedAssets {
        fn index(&self, bundle: &Path) -> BundleAssetIndex<'_> {
            let prefix = image_prefix(bundle);
            let names = raster::named_images_with_prefix(&self.resources, &prefix);
            #[cfg(target_os = "macos")]
            let names = {
                let mut names = names;
                for image in &self.manifest {
                    if let PublishedImage::Catalog {
                        name,
                        resource,
                        scale,
                        point_size,
                        ..
                    } = image
                        && let Some(asset) = name
                            .strip_prefix(&prefix)
                            .and_then(|name| names.get_mut(name))
                    {
                        asset.add_variant(resource, *point_size, *scale);
                    }
                }
                names
            };
            BundleAssetIndex {
                names,
                colors: self.colors.get(bundle).filter(|colors| !colors.is_empty()),
            }
        }
    }

    #[derive(Serialize)]
    struct NamedColor {
        light: [u8; 4],
        dark: [u8; 4],
    }

    #[derive(Default)]
    struct StagedFonts {
        resources: FontResources,
        paths: Vec<PathBuf>,
    }

    #[derive(Serialize)]
    struct BundleAssetIndex<'a> {
        names: BTreeMap<String, raster::NamedImage<'a>>,
        #[serde(skip_serializing_if = "Option::is_none")]
        colors: Option<&'a BTreeMap<String, NamedColor>>,
    }

    #[derive(Serialize)]
    #[serde(rename_all = "camelCase")]
    struct ImageIndex<'a> {
        preview_storage_id: String,
        files: &'a [PublishedImage],
        system_symbol_sizes: BTreeMap<&'a str, (f64, f64)>,
        #[serde(skip_serializing_if = "BTreeSet::is_empty")]
        template_images: &'a BTreeSet<String>,
        #[serde(flatten)]
        app: BundleAssetIndex<'a>,
        #[serde(skip_serializing_if = "BTreeMap::is_empty")]
        bundles: BTreeMap<&'a Path, BundleAssetIndex<'a>>,
        fonts: &'a [PathBuf],
        font_names: Vec<&'a str>,
        #[serde(skip_serializing_if = "<[PathBuf]>::is_empty")]
        bundle_files: &'a [PathBuf],
    }

    #[derive(Serialize)]
    #[serde(untagged)]
    enum PublishedImage {
        File(String),
        #[cfg(target_os = "macos")]
        Catalog {
            name: String,
            resource: String,
            path: String,
            scale: u8,
            #[serde(rename = "pointSize")]
            point_size: (f64, f64),
        },
        #[cfg(target_os = "macos")]
        Unavailable {
            name: String,
            error: String,
        },
    }

    impl PublishedImage {
        fn path(&self) -> Option<&str> {
            match self {
                Self::File(path) => Some(path),
                #[cfg(target_os = "macos")]
                Self::Catalog { path, .. } => Some(path),
                #[cfg(target_os = "macos")]
                Self::Unavailable { .. } => None,
            }
        }
    }

    enum Operation {
        Run(u16),
        Build(u16),
        Compat { json: bool },
        Export(PathBuf),
    }

    struct Scratch(PathBuf);

    static NEXT_SCRATCH_ID: AtomicU64 = AtomicU64::new(0);

    impl Scratch {
        fn new() -> Result<Self> {
            Self::in_directory(&env::temp_dir().canonicalize()?)
        }

        fn in_directory(directory: &Path) -> Result<Self> {
            let stamp = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos();
            let id = NEXT_SCRATCH_ID.fetch_add(1, Ordering::Relaxed);
            let path = directory.join(format!("pilotclaw-{}-{stamp}-{id}", process::id()));
            fs::create_dir(&path)?;
            Ok(Self(path))
        }
    }

    impl Drop for Scratch {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    pub fn run() -> Result<ExitCode> {
        let mut arguments = env::args_os().skip(1);
        let operation = arguments.next().ok_or(USAGE)?;
        if operation == "--help" || operation == "-h" {
            println!("{USAGE}");
            return Ok(ExitCode::SUCCESS);
        }
        if operation == "--version" {
            println!("inlay {}", env!("CARGO_PKG_VERSION"));
            return Ok(ExitCode::SUCCESS);
        }
        if operation == "setup" {
            if arguments.next().is_some() {
                return Err(USAGE.into());
            }
            distribution::setup()?;
            return Ok(ExitCode::SUCCESS);
        }
        if operation == "package" {
            let output = arguments
                .next()
                .ok_or("Usage: inlay package <output directory>")?;
            if arguments.next().is_some() {
                return Err("Usage: inlay package <output directory>".into());
            }
            distribution::package(Path::new(&output))?;
            return Ok(ExitCode::SUCCESS);
        }
        if operation == "studio" {
            let script = distribution::workspace()?.join("scripts/preview_studio.py");
            let status = Command::new("python3")
                .arg(script)
                .arg(env::current_exe()?)
                .args(arguments)
                .status()?;
            return Ok(if status.success() {
                ExitCode::SUCCESS
            } else {
                ExitCode::FAILURE
            });
        }
        let source = PathBuf::from(arguments.next().ok_or(USAGE)?);
        if operation == "targets" {
            if arguments.next().is_some() || !is_xcode_input(&source) {
                return Err(
                    "Usage: inlay targets <project.xcodeproj|workspace.xcworkspace>".into(),
                );
            }
            #[cfg(target_os = "macos")]
            {
                println!("{}", xcode::application_targets(&source.canonicalize()?)?);
                return Ok(ExitCode::SUCCESS);
            }
            #[cfg(not(target_os = "macos"))]
            return Err("Xcode projects can be opened on macOS.".into());
        }
        let mut option = if operation == "export" {
            Some(arguments.next().ok_or(USAGE)?)
        } else {
            None
        };
        let mut target = None;
        let mut target_project = None;
        let mut json_report = false;
        let mut static_kingfisher = false;
        let mut xcode_options = XcodePreviewOptions::default();
        while let Some(argument) = arguments.next() {
            if argument == "--target" {
                if target.is_some() {
                    return Err("Pass only one --target per invocation.".into());
                }
                target = Some(
                    arguments
                        .next()
                        .and_then(|name| name.into_string().ok())
                        .filter(|name| {
                            !name.is_empty()
                                && name != "--json"
                                && name != "--target"
                                && name != "--target-project"
                                && name != "--static-kingfisher"
                                && name != "--without-firebase-analytics"
                                && name != "--without-firebase-crashlytics"
                        })
                        .ok_or("Pass the Xcode target name after --target.")?,
                );
            } else if argument == "--target-project" {
                if target_project.is_some() {
                    return Err("Pass only one --target-project per invocation.".into());
                }
                let project = arguments
                    .next()
                    .map(PathBuf::from)
                    .filter(|path| path.extension().is_some_and(|ext| ext == "xcodeproj"))
                    .ok_or("Pass a .xcodeproj path after --target-project.")?;
                target_project = Some(project);
            } else if argument == "--json" && !json_report {
                json_report = true;
            } else if argument == "--static-kingfisher" {
                static_kingfisher = true;
            } else if argument == "--without-firebase-analytics" {
                xcode_options.without_firebase_analytics = true;
            } else if argument == "--without-firebase-crashlytics" {
                xcode_options.without_firebase_crashlytics = true;
            } else if option.replace(argument).is_some() {
                return Err(USAGE.into());
            }
        }
        if target_project.is_some() && target.is_none() {
            return Err("--target-project requires --target.".into());
        }
        let parse_port = || -> Result<u16> {
            let port = match option.as_deref() {
                Some(value) => value.to_str().ok_or("Port must be a number")?.parse()?,
                None => 8000,
            };
            if port == 0 {
                return Err(USAGE.into());
            }
            Ok(port)
        };
        let operation = if operation == "run" && !json_report {
            Operation::Run(parse_port()?)
        } else if operation == "build" && !json_report {
            Operation::Build(parse_port()?)
        } else if operation == "compat" && option.is_none() {
            Operation::Compat { json: json_report }
        } else if operation == "export" {
            Operation::Export(export_destination(Path::new(&option.ok_or(USAGE)?))?)
        } else {
            return Err(USAGE.into());
        };

        let mut phase = "source";
        let check = (|| -> Result<_> {
            let scratch = Scratch::new()?;
            let input = source.canonicalize()?;
            let selected_project = target_project
                .as_deref()
                .map(Path::canonicalize)
                .transpose()?;
            let mut sources = sources(
                &input,
                target.as_deref(),
                selected_project.as_deref(),
                &scratch.0,
                xcode_options,
            )?;
            #[cfg(target_os = "macos")]
            for link in &sources.skipped_sdk_links {
                eprintln!("{link}");
            }
            if static_kingfisher {
                sources
                    .libraries
                    .retain(|module| module.name != "Kingfisher");
            }
            phase = "swift-build";
            let workspace = distribution::workspace()?;
            let app = build_guest(&workspace, &scratch.0, &sources, static_kingfisher)?;
            phase = "first-screen";
            let mut images = stage_assets(&sources, &scratch.0)?;
            let symbols = Path::new("SystemSymbols");
            stage_image_files(
                &workspace.join("engine/assets"),
                symbols,
                &scratch.0,
                &mut images,
            )?;
            let fonts = stage_fonts(&sources, &scratch.0)?;
            let privacy_manifests = stage_privacy_manifests(&sources, &scratch.0)?;
            let bundle = scratch.0.join(APP_BUNDLE);
            let bundle_files = stage_bundle_files(&sources, &bundle)?;
            let probe_bundle = Scratch::in_directory(&scratch.0)?;
            copy_tree(&bundle, &probe_bundle.0)?;
            let index = scratch.0.join("images.json");
            fs::write(
                &index,
                serde_json::to_vec(&ImageIndex {
                    preview_storage_id: preview_storage_id(&input, sources.target_name.as_deref()),
                    files: &images.manifest,
                    system_symbol_sizes: images
                        .resources
                        .iter()
                        .filter_map(|(path, image)| match image {
                            raster::ImageResource::Raster(image)
                                if Path::new(path).starts_with(symbols) =>
                            {
                                Some((path.as_str(), image.logical_size()))
                            }
                            _ => None,
                        })
                        .collect(),
                    template_images: &images.template_images,
                    app: images.index(Path::new("")),
                    bundles: images
                        .colors
                        .keys()
                        .filter(|bundle| !bundle.as_os_str().is_empty())
                        .map(|bundle| (bundle.as_path(), images.index(bundle)))
                        .collect(),
                    fonts: &fonts.paths,
                    font_names: fonts.resources.names().collect(),
                    bundle_files: &bundle_files,
                })?,
            )?;
            let nodes = probe_guest(
                &app,
                &mut images.resources,
                &fonts.resources,
                &index,
                &workspace,
                &probe_bundle.0,
            )?;
            drop(probe_bundle);
            let mut resources = fonts.paths;
            resources.extend(privacy_manifests);
            Ok((
                workspace,
                scratch,
                app,
                sources.app.paths.len()
                    + sources
                        .libraries
                        .iter()
                        .map(|m| m.paths.len())
                        .sum::<usize>(),
                nodes,
                images.manifest,
                resources,
            ))
        })();
        if matches!(operation, Operation::Compat { json: true }) {
            let report = match &check {
                Ok((_, _, _, files, nodes, _, _)) => json!({
                    "source": source.to_string_lossy(),
                    "passed": true,
                    "phase": phase,
                    "swiftFiles": files,
                    "initialRenderNodes": nodes
                }),
                Err(error) => json!({
                    "source": source.to_string_lossy(),
                    "passed": false,
                    "phase": phase,
                    "diagnostics": error.to_string().lines().collect::<Vec<_>>()
                }),
            };
            println!("{report}");
            return Ok(if check.is_ok() {
                ExitCode::SUCCESS
            } else {
                ExitCode::FAILURE
            });
        }
        let (workspace, scratch, app, files, nodes, images, resources) = match check {
            Err(error) if json_report => {
                return Ok(report_export_error(&source, phase, error.as_ref()));
            }
            result => result?,
        };
        if !json_report {
            println!(
                "{files} Swift file(s): Wasm build and initial iOS render passed ({nodes} nodes)."
            );
        }

        let web = workspace.join("web");
        let server_files;
        let (preview, port, serve) = match operation {
            Operation::Compat { .. } => return Ok(ExitCode::SUCCESS),
            Operation::Export(output) => {
                let size = match export_preview(
                    &workspace, &app, &scratch.0, &output, &images, &resources,
                ) {
                    Err(error) if json_report => {
                        return Ok(report_export_error(&source, "export", error.as_ref()));
                    }
                    result => result?,
                };
                if json_report {
                    println!(
                        "{}",
                        json!({
                            "source": source.to_string_lossy(), "phase": "export", "passed": true,
                            "folder": output.to_string_lossy(), "initialRenderNodes": nodes, "wasmBytes": size
                        })
                    );
                } else {
                    println!(
                        "Exported preview to {} ({size} bytes of app Wasm).",
                        output.display()
                    );
                }
                return Ok(ExitCode::SUCCESS);
            }
            Operation::Run(port) => {
                server_files = Scratch::new()?;
                let isolated = &server_files.0;
                for entry in fs::read_dir(&web)? {
                    let entry = entry?;
                    if entry.file_type()?.is_file() {
                        fs::copy(entry.path(), isolated.join(entry.file_name()))?;
                    }
                }
                (isolated.clone(), port, true)
            }
            Operation::Build(port) => (web, port, false),
        };
        let staged_artifact =
            build_browser_assets(&workspace, &preview, &app, &scratch.0, &images, &resources)?;
        drop(scratch);
        println!("Preview: http://127.0.0.1:{port}/?app=ios ({staged_artifact} bytes of app Wasm)");
        if serve {
            let mut server = Command::new("python3")
                .args(["-u", "-c", SERVE_PREVIEW])
                .arg(preview)
                .arg(port.to_string())
                .stdin(Stdio::piped())
                .spawn()?;
            // Keep the server's stdin open until the CLI exits.
            let _server_lifetime = server.stdin.take();
            let status = server.wait()?;
            if !status.success() {
                return Err(format!("Preview server exited with {status}").into());
            }
        }
        Ok(ExitCode::SUCCESS)
    }

    fn report_export_error(source: &Path, phase: &str, error: &dyn Error) -> ExitCode {
        println!(
            "{}",
            json!({
                "source": source.to_string_lossy(), "passed": false, "phase": phase,
                "diagnostics": error.to_string().lines().collect::<Vec<_>>()
            })
        );
        ExitCode::FAILURE
    }

    fn export_destination(path: &Path) -> Result<PathBuf> {
        let destination = env::current_dir()?.join(path);
        match fs::symlink_metadata(&destination) {
            Ok(info) if info.is_dir() && fs::read_dir(&destination)?.next().is_none() => {}
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
            Err(error) => return Err(error.into()),
            _ => {
                return Err(format!(
                    "Choose a new or empty export directory. {} already contains files or is not a directory.",
                    destination.display()
                )
                .into());
            }
        }
        Ok(destination)
    }

    fn export_preview(
        workspace: &Path,
        app: &Path,
        scratch: &Path,
        output: &Path,
        images: &[PublishedImage],
        resources: &[PathBuf],
    ) -> Result<u64> {
        let parent = output
            .parent()
            .ok_or("The export directory needs a parent")?;
        fs::create_dir_all(parent)?;
        let staging = Scratch::in_directory(parent)?;
        let preview = staging.0.join("preview");
        fs::create_dir(&preview)?;
        let web = workspace.join("web");
        fs::copy(web.join("embed.html"), preview.join("index.html"))?;
        for file in [
            "embed.js",
            "preview.js",
            "drag-gesture.js",
            "web-view.js",
            "preview.css",
            "ios-app.js",
            "downloads.js",
            "guest.js",
            "swift-tasks.mjs",
            "swiftdata-store.mjs",
        ] {
            fs::copy(web.join(file), preview.join(file))?;
        }
        let size = build_browser_assets(workspace, &preview, app, scratch, images, resources)?;
        fs::rename(&preview, output)
            .map_err(|error| format!("Could not export to {}. {error}", output.display()))?;
        Ok(size)
    }

    fn preview_storage_id(input: &Path, target_name: Option<&str>) -> String {
        // Source content and the output path can change between builds of the same app.
        // Publish the digest so exported previews do not expose the local source path.
        let mut hash = Sha256::new();
        hash.update(input.as_os_str().as_encoded_bytes());
        hash.update([0]);
        hash.update(target_name.unwrap_or_default().as_bytes());
        format!("{:x}", hash.finalize())
    }

    fn sources(
        input: &Path,
        target: Option<&str>,
        target_project: Option<&Path>,
        scratch: &Path,
        xcode_options: XcodePreviewOptions,
    ) -> Result<Sources> {
        if is_xcode_input(input) {
            let target = target.ok_or(
                "Pass --target <name> to select an application target in the Xcode input.",
            )?;
            #[cfg(target_os = "macos")]
            return xcode::sources(input, target, target_project, xcode_options);
            #[cfg(not(target_os = "macos"))]
            return Err(
                format!("Open the Xcode project on macOS to preview target {target:?}.").into(),
            );
        }
        if target.is_some() || target_project.is_some() {
            return Err("--target requires an .xcodeproj or .xcworkspace input.".into());
        }
        if xcode_options.without_firebase_analytics {
            return Err(
                "--without-firebase-analytics requires an .xcodeproj or .xcworkspace input.".into(),
            );
        }
        if xcode_options.without_firebase_crashlytics {
            return Err(
                "--without-firebase-crashlytics requires an .xcodeproj or .xcworkspace input."
                    .into(),
            );
        }
        if input.is_file() {
            if !is_swift(input) {
                return Err("Choose a Swift source file or the directory of an app target.".into());
            }
            let root = input
                .parent()
                .ok_or("Swift file has no parent directory")?
                .to_owned();
            let path = PathBuf::from(input.file_name().ok_or("Swift file has no name")?);
            return Ok(Sources {
                root,
                app: SwiftModule::standalone(vec![path]),
                target_name: None,
                libraries: Vec::new(),
                #[cfg(target_os = "macos")]
                c_libraries: Vec::new(),
                browser_modules: BTreeSet::new(),
                #[cfg(target_os = "macos")]
                host_tools: Vec::new(),
                #[cfg(target_os = "macos")]
                catalogs: None,
                #[cfg(target_os = "macos")]
                font_paths: None,
                #[cfg(target_os = "macos")]
                skipped_sdk_links: Vec::new(),
                api_info_plist: None,
                privacy_manifests: BTreeMap::new(),
                bundle_files: BTreeMap::new(),
            });
        }

        let (root, entries, exclude, target_name) = if input.join("Package.swift").is_file() {
            let output = swift_command("swift")
                .args(["package", "--package-path"])
                .arg(input)
                .arg("dump-package")
                .env("TMPDIR", scratch)
                .output()?;
            let manifest: Manifest =
                serde_json::from_str(&checked(output, "Reading Swift package")?)?;
            let mut executable = manifest
                .targets
                .into_iter()
                .filter(|target| target.kind == "executable");
            let target = executable
                .next()
                .ok_or("Choose a package with one executable iOS target.")?;
            if executable.next().is_some()
                || !target.dependencies.is_empty()
                || !target.resources.is_empty()
            {
                return Err("Choose one self-contained iOS executable target with no package target dependencies or resources.".into());
            }
            let root = input
                .join(
                    target
                        .path
                        .unwrap_or_else(|| Path::new("Sources").join(&target.name)),
                )
                .canonicalize()?;
            if !root.starts_with(input) {
                return Err(
                    "The Swift target's source directory falls outside its package.".into(),
                );
            }
            (
                root,
                target.sources.unwrap_or_else(|| vec![PathBuf::from(".")]),
                target.exclude,
                Some(target.name),
            )
        } else {
            (input.to_owned(), vec![PathBuf::from(".")], Vec::new(), None)
        };

        let mut paths = Vec::new();
        for entry in entries {
            let candidate = root.join(entry).canonicalize()?;
            if !candidate.starts_with(&root) {
                return Err("Swift source falls outside the selected app directory.".into());
            }
            collect_swift(&root, &candidate, &exclude, &mut paths)?;
        }
        paths.sort();
        paths.dedup();
        if paths.is_empty() {
            return Err("No Swift sources found. Select the SwiftUI executable package or the app's source folder.".into());
        }
        Ok(Sources {
            root,
            app: SwiftModule::standalone(paths),
            target_name,
            libraries: Vec::new(),
            #[cfg(target_os = "macos")]
            c_libraries: Vec::new(),
            browser_modules: BTreeSet::new(),
            #[cfg(target_os = "macos")]
            host_tools: Vec::new(),
            #[cfg(target_os = "macos")]
            catalogs: None,
            #[cfg(target_os = "macos")]
            font_paths: None,
            #[cfg(target_os = "macos")]
            skipped_sdk_links: Vec::new(),
            api_info_plist: None,
            privacy_manifests: BTreeMap::new(),
            bundle_files: BTreeMap::new(),
        })
    }

    fn is_xcode_input(path: &Path) -> bool {
        path.extension()
            .is_some_and(|ext| ext == "xcodeproj" || ext == "xcworkspace")
    }
    fn is_swift(path: &Path) -> bool {
        path.extension()
            .is_some_and(|extension| extension == "swift")
            && path.file_name().is_some_and(|name| name != "Package.swift")
    }

    fn collect_swift(
        root: &Path,
        path: &Path,
        exclude: &[PathBuf],
        sources: &mut Vec<PathBuf>,
    ) -> Result<()> {
        let relative = path.strip_prefix(root)?;
        if exclude.iter().any(|entry| relative.starts_with(entry)) {
            return Ok(());
        }
        if path.is_file() {
            if is_swift(path) {
                sources.push(relative.to_owned());
            }
        } else {
            for entry in fs::read_dir(path)? {
                let entry = entry?;
                let kind = entry.file_type()?;
                if entry.file_name().to_string_lossy().starts_with('.') {
                    continue;
                }
                if kind.is_symlink() && is_swift(&entry.path()) {
                    return Err(format!(
                        "Select the Swift source directly instead of using the link {}.",
                        entry.path().display()
                    )
                    .into());
                }
                if kind.is_file() || kind.is_dir() {
                    collect_swift(root, &entry.path(), exclude, sources)?;
                }
            }
        }
        Ok(())
    }

    fn stage_swift_sources(
        root: &Path,
        destination: &Path,
        files: &[PathBuf],
    ) -> Result<Vec<(PathBuf, PathBuf)>> {
        let mut staged = Vec::with_capacity(files.len());
        for (index, path) in files.iter().enumerate() {
            let filename = path.file_name().ok_or("Swift source has no filename.")?;
            let parent = destination.join(index.to_string());
            // SwiftPM ignores hidden directories even when the manifest lists their files.
            let name = filename.to_string_lossy();
            let output = if name.starts_with('.') {
                parent.join(format!("Source{name}"))
            } else {
                parent.join(filename)
            };
            let source = root.join(path);
            fs::create_dir_all(parent)?;
            fs::copy(&source, &output)?;
            staged.push((output, source));
        }
        Ok(staged)
    }

    fn wasm_target_directory(workspace: &Path) -> Result<PathBuf> {
        let override_target = ["CARGO_TARGET_DIR", "CARGO_BUILD_TARGET_DIR"]
            .into_iter()
            .filter_map(env::var_os)
            .find(|value| !value.is_empty());
        if let Some(target) = override_target {
            return Ok(env::current_dir()?.join(target).join("pilotclaw-wasm"));
        }

        if let Ok(output) = Command::new("git")
            .arg("-C")
            .arg(workspace)
            .args([
                "rev-parse",
                "--path-format=absolute",
                "--show-toplevel",
                "--git-common-dir",
            ])
            .output()
            && output.status.success()
            && let Ok(paths) = std::str::from_utf8(&output.stdout)
        {
            let mut paths = paths.lines();
            if let (Some(root), Some(common)) = (paths.next(), paths.next())
                && Path::new(root) == workspace
                && Path::new(common).is_absolute()
            {
                return Ok(Path::new(common).join("pilotclaw/wasm-target"));
            }
        }

        Ok(workspace.join("engine/target"))
    }

    fn with_wasm_target<T>(
        workspace: &Path,
        triple: &str,
        build: impl FnOnce(&Path, &Path) -> Result<T>,
    ) -> Result<T> {
        let target = wasm_target_directory(workspace)?;
        fs::create_dir_all(&target)?;
        let lock = fs::OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(false)
            .open(target.join(".pilotclaw-build.lock"))?;
        // Cargo locks compilation, but the next checkout could replace the
        // resulting artifact before Swift or wasm-bindgen reads it.
        lock.lock()?;
        let manifest = workspace.join("engine/Cargo.toml");
        let owner = target.join(format!(".pilotclaw-{triple}-checkout"));
        let checkout = workspace
            .to_str()
            .ok_or("The PilotClaw directory must be valid UTF-8")?;
        let previous = match fs::read_to_string(&owner) {
            Ok(previous) => Some(previous),
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => None,
            Err(error) => return Err(error.into()),
        };
        if previous.as_deref() != Some(checkout) {
            // Keep registry artifacts but rebuild local crates. Cargo can
            // otherwise reuse an artifact from a checkout with older mtimes.
            let compiled_target = target.join(triple);
            if compiled_target.is_dir() {
                let tag = target.join("CACHEDIR.TAG");
                let compiled_tag = compiled_target.join("CACHEDIR.TAG");
                // Cargo can tag only the cross-target subdirectory on build,
                // while package-scoped cleaning checks the root tag.
                if !tag.exists() && compiled_tag.is_file() {
                    fs::copy(compiled_tag, tag)?;
                }
                checked(
                    cargo_command()
                        .args(["clean", "--release", "--manifest-path"])
                        .arg(&manifest)
                        .arg("--target-dir")
                        .arg(&target)
                        .args([
                            "--target",
                            triple,
                            "-p",
                            "pilotclaw-layout",
                            "-p",
                            "pilotclaw-engine",
                        ])
                        .output()?,
                    "Switching the Wasm cache to this checkout",
                )?;
            }
            fs::write(owner, checkout)?;
        }
        build(&manifest, &target)
    }

    fn swift_open_ui(workspace: &Path) -> Result<PathBuf> {
        let prebuilt = workspace.join("prebuilt");
        if prebuilt.is_dir() {
            return Ok(prebuilt.join("SwiftOpenUI"));
        }
        let path = checked(
            Command::new("python3")
                .arg(workspace.join("scripts/prepare_swift_open_ui.py"))
                .output()?,
            "Preparing PilotClaw's SwiftOpenUI dependency",
        )?;
        Ok(PathBuf::from(path.trim_end_matches('\n')))
    }

    fn build_guest_layout(workspace: &Path, layout: &Path) -> Result<()> {
        let prebuilt = workspace.join("prebuilt");
        if prebuilt.is_dir() {
            fs::copy(prebuilt.join("libpilotclaw_engine.a"), layout)?;
            return Ok(());
        }
        with_wasm_target(workspace, "wasm32-wasip1", |manifest, target| {
            checked(
                cargo_command()
                    .args(["rustc", "--locked", "--manifest-path"])
                    .arg(manifest)
                    .arg("--target-dir")
                    .arg(target)
                    .args([
                        "--lib",
                        "--target",
                        "wasm32-wasip1",
                        "--release",
                        "--crate-type",
                        "staticlib",
                    ])
                    .output()?,
                "Building the guest layout engine",
            )?;
            fs::copy(
                target.join("wasm32-wasip1/release/libpilotclaw_engine.a"),
                layout,
            )?;
            Ok(())
        })
    }

    fn build_guest(
        workspace: &Path,
        scratch: &Path,
        sources: &Sources,
        add_kingfisher_to_app: bool,
    ) -> Result<PathBuf> {
        let swift_scratch = Scratch::in_directory(scratch)?;
        let package = &swift_scratch.0;
        #[cfg(target_os = "macos")]
        let host_executables =
            xcode::build_host_tools(&sources.root, package, &sources.host_tools)?;
        let layout = package.join("libpilotclaw_engine.a");
        build_guest_layout(workspace, &layout)?;
        let mut modules = sources
            .libraries
            .iter()
            .map(|module| (module, format!("Modules/{}", module.name), false))
            .collect::<Vec<_>>();
        modules.push((&sources.app, "App".into(), true));
        let use_network_shim = modules
            .iter()
            .all(|(module, _, _)| module.name != "Network");
        let mut declarations = Vec::new();
        #[cfg(target_os = "macos")]
        for library in &sources.c_libraries {
            declarations.push(xcode::stage_c_library(&sources.root, package, library)?);
        }
        let mut browser_modules = sources.browser_modules.clone();
        if add_kingfisher_to_app {
            browser_modules.insert(BrowserModule::Kingfisher);
        }
        for browser_module in browser_modules {
            // The facade preserves both imports and module-qualified lookups.
            let name = browser_module.name();
            let (product, source) = browser_module.facade();
            let facade = package.join("Modules").join(name);
            fs::create_dir_all(&facade)?;
            fs::write(facade.join("Exports.swift"), source)?;
            let dependencies = product
                .map(|product| format!(r#".product(name: "{product}", package: "ios")"#))
                .unwrap_or_default();
            declarations.push(format!(
                r#".target(name: "{name}", dependencies: [{dependencies}], path: "Modules/{name}")"#
            ));
        }
        let mut staged_sources = Vec::new();
        for (module, relative, executable) in &modules {
            staged_sources.extend(stage_swift_sources(
                &sources.root,
                &package.join(relative),
                &module.paths,
            )?);
            let mut dependencies = vec![
                r#".product(name: "SwiftUI", package: "ios")"#.to_owned(),
                r#".product(name: "UIKit", package: "ios")"#.to_owned(),
                r#".product(name: "WebKit", package: "ios")"#.to_owned(),
                r#".product(name: "CoreGraphics", package: "ios")"#.to_owned(),
                r#".product(name: "QuartzCore", package: "ios")"#.to_owned(),
                r#".product(name: "ImageIO", package: "ios")"#.to_owned(),
                r#".product(name: "Combine", package: "ios")"#.to_owned(),
                r#".product(name: "PilotClawFoundation", package: "ios")"#.to_owned(),
                r#".product(name: "FoundationNetworking", package: "ios")"#.to_owned(),
                r#".product(name: "ObjectiveC", package: "ios")"#.to_owned(),
                r#".product(name: "Security", package: "ios")"#.to_owned(),
                r#".product(name: "os", package: "ios")"#.to_owned(),
                r#".product(name: "OSLog", package: "ios")"#.to_owned(),
                r#".product(name: "Dispatch", package: "ios", moduleAliases: ["PilotClawDispatch": "Dispatch"])"#.to_owned(),
                r#".product(name: "SwiftData", package: "ios")"#.to_owned(),
            ];
            if use_network_shim {
                dependencies.push(r#".product(name: "Network", package: "network")"#.to_owned());
            }
            if add_kingfisher_to_app
                && *executable
                && !module.dependencies.iter().any(|name| name == "Kingfisher")
            {
                dependencies.push(r#".target(name: "Kingfisher")"#.to_owned());
            }
            for dependency in &module.dependencies {
                dependencies.push(format!(
                    ".target(name: {})",
                    serde_json::to_string(dependency)?
                ));
            }
            let kind = if *executable {
                "executableTarget"
            } else {
                "target"
            };
            let language_mode = module.language_mode.manifest_value();
            #[cfg(target_os = "macos")]
            let plugin_setting = xcode::plugin_setting(&module.macro_plugins, &host_executables)?;
            #[cfg(not(target_os = "macos"))]
            let plugin_setting = "";
            // Apple's Foundation exposes Dispatch to each importing file. The
            // WASI SDK's Foundation is already built, so supply Dispatch in
            // the generated targets without replacing Foundation or editing sources.
            declarations.push(format!(
                r#".{kind}(name: {}, dependencies: [{}], path: {}, swiftSettings: [
                    .swiftLanguageMode({language_mode}),
                    .unsafeFlags([
                        "-Xfrontend", "-import-module", "-Xfrontend", "Dispatch",
                        "-Xfrontend", "-import-module", "-Xfrontend", "PilotClawFoundation",
                        "-Xfrontend", "-import-module", "-Xfrontend", "FoundationNetworking"
                    ], .when(platforms: [.wasi])){plugin_setting}
                ])"#,
                serde_json::to_string(&module.name)?,
                dependencies.join(", "),
                serde_json::to_string(relative)?,
            ));
        }
        let ios = workspace.join("ios");
        let mut packages = vec![ios.clone()];
        // SwiftPM reserves target names even for products the app does not use.
        if use_network_shim {
            packages.push(ios.join("Network"));
        }
        let packages = packages
            .iter()
            .map(|path| -> Result<String> {
                let path = path
                    .to_str()
                    .ok_or("The PilotClaw directory must be valid UTF-8")?;
                if path.chars().any(char::is_control) {
                    return Err("The PilotClaw directory contains a control character.".into());
                }
                Ok(format!(".package(path: {})", serde_json::to_string(path)?))
            })
            .collect::<Result<Vec<_>>>()?
            .join(", ");
        let app_module = serde_json::to_string(&sources.app.name)?;
        let declarations = declarations.join(",\n        ");
        fs::write(
            package.join("Package.swift"),
            format!(
                r#"// swift-tools-version: 6.4
import PackageDescription
let package = Package(
    name: "PilotClawApp",
    products: [.executable(name: "PilotClawApp", targets: [{app_module}])],
    dependencies: [{packages}],
    targets: [
        {declarations}
    ]
)
"#
            ),
        )?;

        let swift_open_ui = swift_open_ui(workspace)?;
        let swift_build = || {
            let mut command = swift_command("swift");
            command
                .env("TMPDIR", package)
                .env("PILOTCLAW_SWIFTOPENUI_PATH", &swift_open_ui)
                .args(["build", "--package-path"])
                .arg(package)
                .arg("--scratch-path")
                .arg(package.join(".build"))
                .args([
                    "--swift-sdk",
                    SDK,
                    "--configuration",
                    "release",
                    "--no-color-diagnostics",
                ]);
            command
        };
        let mut command = swift_build();
        #[cfg(target_os = "macos")]
        if let Some(plugin_path) = apple_host_macros::external_plugin_path(package)? {
            command
                .args(["-Xswiftc", "-external-plugin-path", "-Xswiftc"])
                .arg(plugin_path);
        }
        let output = command
            .args([
                "-Xswiftc",
                "-Osize",
                "-Xswiftc",
                "-Xclang-linker",
                "-Xswiftc",
                "-mexec-model=reactor",
                // Recursive SwiftUI rendering and frame encoding need more than the default Wasm stack.
                "-Xlinker",
                "-z",
                "-Xlinker",
                "stack-size=1048576",
                "-Xlinker",
                "--export=__main_argc_argv",
                "-Xlinker",
                "--export=pilotclaw_app_mount",
                "-Xlinker",
                "--export=pilotclaw_app_layout_views",
                "-Xlinker",
                "--export=pilotclaw_app_web_event",
                "-Xlinker",
                "--export=pilotclaw_app_install_executors",
                "-Xlinker",
                "--export=pilotclaw_app_run_task",
                "-Xlinker",
                "--export=pilotclaw_app_refresh",
                "-Xlinker",
                "--export=pilotclaw_app_set_images",
                "-Xlinker",
                "--export=pilotclaw_app_resolve_image",
                "-Xlinker",
                "--export=pilotclaw_app_resolve_http",
                "-Xlinker",
                "--export=pilotclaw_app_receive_http",
                "-Xlinker",
                "--export=pilotclaw_app_set_preferences",
                "-Xlinker",
                "--export=pilotclaw_app_set_connectivity",
                "-Xlinker",
                "--export=pilotclaw_app_tap",
                "-Xlinker",
                "--export=pilotclaw_app_finish_motion",
                "-Xlinker",
                "--export=pilotclaw_app_record_scroll",
                "-Xlinker",
                "--export=pilotclaw_app_edit",
                "-Xlinker",
                "--export=pilotclaw_app_focus_input",
                "-Xlinker",
                "--export=pilotclaw_app_slider",
                "-Xlinker",
                "--export=pilotclaw_app_gesture",
                "-Xlinker",
                "--strip-all",
            ])
            .arg("-Xlinker")
            .arg(layout)
            .output()?;
        if !output.status.success() {
            let lines = diagnostic_lines(&output, &staged_sources);
            return Err(format!("iOS Wasm build failed.\n{lines}").into());
        }
        let directory = checked(
            swift_build().arg("--show-bin-path").output()?,
            "Locating the Wasm build",
        )?;
        let app = scratch.join("App.wasm");
        fs::rename(Path::new(directory.trim()).join("PilotClawApp.wasm"), &app)?;
        Ok(app)
    }

    fn diagnostic_lines(output: &Output, staged_sources: &[(PathBuf, PathBuf)]) -> String {
        let paths = staged_sources
            .iter()
            .map(|(staged, original)| (staged.to_string_lossy(), original.to_string_lossy()))
            .collect::<Vec<_>>();
        let mut errors = Vec::new();
        for stream in [&output.stdout, &output.stderr] {
            for line in String::from_utf8_lossy(stream)
                .lines()
                .filter(|line| line.contains("error:"))
            {
                let mut line = line.to_owned();
                for (staged, original) in &paths {
                    if line.contains(staged.as_ref()) {
                        line = line.replace(staged.as_ref(), original.as_ref());
                    }
                }
                if !errors.contains(&line) {
                    errors.push(line);
                }
            }
        }
        if errors.is_empty() {
            String::from_utf8_lossy(&output.stderr).into_owned()
        } else {
            errors.join("\n")
        }
    }

    fn probe_guest(
        app: &Path,
        images: &mut raster::ImageResources,
        fonts: &FontResources,
        index: &Path,
        workspace: &Path,
        bundle: &Path,
    ) -> Result<usize> {
        let directory = app.parent().ok_or("Missing app build directory")?;
        let probe_errors = directory.join("probe-stderr");
        let mut child = Command::new("node")
            .env("TMPDIR", directory)
            .args(["--no-warnings", "--input-type=module", "-e", PROBE])
            .arg(app)
            .arg(workspace.join("web/swift-tasks.mjs"))
            .arg(bundle)
            .arg(workspace.join("web/swiftdata-store.mjs"))
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(fs::File::create(&probe_errors)?)
            .spawn()?;
        let mut input = child.stdin.take().ok_or("Missing probe input pipe")?;
        let mut output = BufReader::new(child.stdout.take().ok_or("Missing probe output pipe")?);
        let result = (|| -> Result<usize> {
            #[derive(Deserialize)]
            struct Bitmap {
                id: u32,
                width: u32,
                height: u32,
                scale: f64,
            }
            fn send(input: &mut impl Write, bytes: &[u8]) -> Result<()> {
                input.write_all(&u32::try_from(bytes.len())?.to_le_bytes())?;
                input.write_all(bytes)?;
                Ok(())
            }

            send(&mut input, &fs::read(index)?)?;
            let mut previous = String::new();
            for pass in 0..=4 {
                let mut line = Vec::new();
                let frame: Value = loop {
                    if output.read_until(b'\n', &mut line)? == 0 {
                        return Err("The guest did not publish a view tree.".into());
                    }
                    if let Some(frame) = line.strip_prefix(b"PILOTCLAW_FRAME ") {
                        break serde_json::from_slice(frame)?;
                    }
                    line.clear();
                };
                if let Some(error) = frame.get("error").and_then(Value::as_str) {
                    return Err(error.to_owned().into());
                }
                if let Some(uploads) = frame.get("bitmapUploads") {
                    for bitmap in Vec::<Bitmap>::deserialize(uploads)? {
                        images.insert(
                            raster::bitmap_name(bitmap.id),
                            raster::ImageResource::Raster(raster::Raster {
                                pixels: (bitmap.width, bitmap.height),
                                catalog_size: Some((
                                    f64::from(bitmap.width) / bitmap.scale,
                                    f64::from(bitmap.height) / bitmap.scale,
                                )),
                            }),
                        );
                    }
                }
                let root = frame
                    .get("root")
                    .ok_or("The guest did not publish a view tree.")?;
                let scene =
                    Scene::from_tree_with_resources(&root.to_string(), 320, 420, images, fonts)
                        .map_err(|error| format!("Could not lay out the first screen. {error}"))?;
                if frame.get("needsLayoutFeedback").and_then(Value::as_bool) != Some(true) {
                    return Ok(scene.nodes().len());
                }
                let feedback = scene.layout_feedback_json()?;
                if feedback == previous {
                    return Ok(scene.nodes().len());
                }
                if pass < 4 {
                    send(&mut input, feedback.as_bytes())?;
                    previous = feedback;
                }
            }
            Err("View layout feedback did not settle.".into())
        })();
        drop(input);
        // Drain stdout before waiting so a guest's trailing diagnostics can finish.
        let _ = std::io::copy(&mut output, &mut std::io::sink());
        let status = child.wait()?;
        if status.code().is_none() {
            let stderr = fs::read_to_string(&probe_errors).unwrap_or_default();
            return Err(format!(
                "iOS app could not render its first screen. Node terminated with {status}.\n{stderr}"
            )
            .into());
        }
        match result {
            Ok(nodes) if status.success() => Ok(nodes),
            result => {
                let stderr = fs::read_to_string(probe_errors).unwrap_or_default();
                let reason = result.err().map_or_else(
                    || format!("Node exited with {status}"),
                    |error| error.to_string(),
                );
                Err(format!("iOS app could not render its first screen. {reason}\n{stderr}").into())
            }
        }
    }

    fn build_browser_renderer(workspace: &Path, assets: &Path) -> Result<()> {
        let prebuilt = workspace.join("prebuilt");
        if prebuilt.is_dir() {
            return copy_tree(&prebuilt.join("browser"), assets);
        }
        with_wasm_target(workspace, "wasm32-unknown-unknown", |manifest, target| {
            checked(
                cargo_command()
                    .args(["build", "--lib", "--locked", "--manifest-path"])
                    .arg(manifest)
                    .arg("--target-dir")
                    .arg(target)
                    .args(["--target", "wasm32-unknown-unknown", "--release"])
                    .output()?,
                "Building the Rust renderer",
            )?;
            checked(
                Command::new("wasm-bindgen")
                    .args(["--target", "web", "--out-dir"])
                    .arg(assets)
                    .arg(target.join("wasm32-unknown-unknown/release/pilotclaw_engine.wasm"))
                    .output()?,
                "Generating browser bindings",
            )?;
            Ok(())
        })
    }

    fn build_browser_wasi(workspace: &Path, scratch: &Path, destination: &Path) -> Result<()> {
        let prebuilt = workspace.join("prebuilt");
        if prebuilt.is_dir() {
            return copy_tree(&prebuilt.join("wasi"), destination);
        }
        let wasi_package = scratch.join("wasi");
        fs::create_dir(&wasi_package)?;
        for file in ["package.json", "package-lock.json"] {
            fs::copy(
                workspace.join("examples/swift-counter").join(file),
                wasi_package.join(file),
            )?;
        }
        checked(
            Command::new("npm")
                .args(["ci", "--ignore-scripts", "--no-audit", "--no-fund"])
                .env("TMPDIR", &wasi_package)
                .current_dir(&wasi_package)
                .output()?,
            "Installing the browser WASI adapter",
        )?;
        let adapter = wasi_package.join("node_modules/@bjorn3/browser_wasi_shim");
        copy_tree(&adapter.join("dist"), destination)?;
        for name in ["LICENSE-APACHE", "LICENSE-MIT"] {
            fs::copy(adapter.join(name), destination.join(name))?;
        }
        Ok(())
    }

    fn build_browser_assets(
        workspace: &Path,
        preview: &Path,
        app: &Path,
        scratch: &Path,
        images: &[PublishedImage],
        resources: &[PathBuf],
    ) -> Result<u64> {
        let engine = workspace.join("engine");
        let assets = preview.join("pkg");
        let ios = assets.join("ios");
        fs::create_dir_all(&ios)?;
        for notice in [
            "OFL-AtkinsonHyperlegible.txt",
            "OFL-AtkinsonHyperlegibleNext.txt",
            "OFL-NotoSansKR.txt",
        ] {
            fs::copy(engine.join("assets").join(notice), assets.join(notice))?;
        }
        build_browser_renderer(workspace, &assets)?;
        build_browser_wasi(workspace, scratch, &ios.join("wasi"))?;
        copy_tree(&scratch.join(APP_BUNDLE), &ios.join(APP_BUNDLE))?;
        for path in images
            .iter()
            .filter_map(PublishedImage::path)
            .map(Path::new)
            .chain(resources.iter().map(PathBuf::as_path))
        {
            let destination = ios.join(path);
            fs::create_dir_all(destination.parent().ok_or("Missing resource directory")?)?;
            fs::copy(scratch.join(path), destination)?;
        }
        fs::copy(scratch.join("images.json"), ios.join("images.json"))?;
        let draft = ios.join(format!(
            ".{}.wasm",
            scratch
                .file_name()
                .ok_or("Missing build ID")?
                .to_string_lossy()
        ));
        let size = fs::copy(app, &draft)?;
        fs::rename(&draft, ios.join("App.wasm"))?;
        Ok(size)
    }

    fn stage_assets(sources: &Sources, scratch: &Path) -> Result<StagedAssets> {
        #[cfg(target_os = "macos")]
        if let Some(catalogs) = &sources.catalogs {
            return asset_catalog::stage(&sources.root, catalogs, scratch);
        }

        let resources = sources.root.join("Resources");
        let mut images = StagedAssets::default();
        if !resources.try_exists()? {
            return Ok(images);
        }
        if !fs::symlink_metadata(&resources)?.is_dir() {
            return Err("Resources must be a directory inside the selected app.".into());
        }
        stage_image_files(&sources.root, Path::new("Resources"), scratch, &mut images)?;
        Ok(images)
    }

    fn stage_image_files(
        root: &Path,
        directory: &Path,
        scratch: &Path,
        images: &mut StagedAssets,
    ) -> Result<()> {
        let mut paths = Vec::new();
        collect_resources(
            root,
            &root.join(directory),
            |path| raster::format(path).is_some(),
            &mut paths,
        )?;
        paths.sort();
        for path in paths {
            let name = image_name(&path)?;
            let raster = stage_raster(&root.join(&path), &scratch.join(path), None)?;
            images
                .resources
                .insert(name.clone(), raster::ImageResource::Raster(raster));
            images.manifest.push(PublishedImage::File(name));
        }
        Ok(())
    }

    fn stage_fonts(sources: &Sources, scratch: &Path) -> Result<StagedFonts> {
        #[cfg(target_os = "macos")]
        let selected = sources.font_paths.as_deref();
        #[cfg(not(target_os = "macos"))]
        let selected: Option<&[PathBuf]> = None;

        let mut discovered = Vec::new();
        let paths = if let Some(paths) = selected {
            paths
        } else {
            let resources = sources.root.join("Resources");
            if resources.try_exists()? {
                if !fs::symlink_metadata(&resources)?.is_dir() {
                    return Err("Resources must be a directory inside the selected app.".into());
                }
                collect_resources(&sources.root, &resources, is_font, &mut discovered)?;
                discovered.sort();
            }
            &discovered
        };
        let mut fonts = StagedFonts::default();
        if !paths.is_empty() {
            fs::create_dir(scratch.join("fonts"))?;
        }
        for (index, path) in paths.iter().enumerate() {
            let source = sources.root.join(path);
            let data = fs::read(&source)?;
            let staged = PathBuf::from(format!("fonts/{index}.font"));
            fs::write(scratch.join(&staged), &data)?;
            fonts.resources.register(data).map_err(|error| {
                format!(
                    "Could not register bundled font {}. {error}",
                    path.display()
                )
            })?;
            fonts.paths.push(staged);
        }
        Ok(fonts)
    }

    fn stage_privacy_manifests(sources: &Sources, scratch: &Path) -> Result<Vec<PathBuf>> {
        stage_resource_files(&sources.root, &sources.privacy_manifests, scratch)
    }

    fn stage_bundle_files(sources: &Sources, bundle: &Path) -> Result<Vec<PathBuf>> {
        fs::create_dir_all(bundle)?;
        #[cfg(target_os = "macos")]
        if let Some(catalogs) = &sources.catalogs {
            for directory in catalogs.keys() {
                fs::create_dir_all(bundle.join(directory))?;
            }
        }
        let mut files = stage_resource_files(&sources.root, &sources.bundle_files, bundle)?;
        if let Some(plist) = &sources.api_info_plist {
            let name = PathBuf::from("Info.plist");
            if sources.bundle_files.contains_key(&name) {
                return Err("The app includes Info.plist in Copy Bundle Resources. Use the target's INFOPLIST_FILE for API_BASE_URL.".into());
            }
            fs::write(bundle.join(&name), plist)?;
            files.push(name);
        }
        Ok(files)
    }

    fn stage_resource_files(
        root: &Path,
        input: &BTreeMap<PathBuf, PathBuf>,
        output: &Path,
    ) -> Result<Vec<PathBuf>> {
        let mut files = Vec::with_capacity(input.len());
        for (destination, source) in input {
            let source = root.join(source).canonicalize()?;
            if !source.starts_with(root) || !source.is_file() {
                return Err(format!(
                    "Bundle resource {} must be a file inside the selected Xcode input.",
                    source.display()
                )
                .into());
            }
            let staged = output.join(destination);
            fs::create_dir_all(staged.parent().ok_or("Missing bundle resource directory")?)?;
            fs::copy(source, staged)?;
            files.push(destination.clone());
        }
        Ok(files)
    }

    fn is_font(path: &Path) -> bool {
        path.extension()
            .and_then(|extension| extension.to_str())
            .is_some_and(|extension| {
                extension.eq_ignore_ascii_case("ttf") || extension.eq_ignore_ascii_case("otf")
            })
    }

    fn stage_raster(
        source: &Path,
        staged: &Path,
        catalog_scale: Option<u8>,
    ) -> Result<raster::Raster> {
        let name = source.to_str().ok_or("Image paths must be valid UTF-8.")?;
        let image = raster::decode(name, BufReader::new(fs::File::open(source)?))?;
        fs::create_dir_all(staged.parent().ok_or("Missing image directory")?)?;
        fs::copy(source, staged)?;
        Ok(raster::Raster {
            pixels: (image.width(), image.height()),
            catalog_size: catalog_scale.map(|scale| {
                let scale = f64::from(scale);
                (
                    f64::from(image.width()) / scale,
                    f64::from(image.height()) / scale,
                )
            }),
        })
    }

    fn image_name(path: &Path) -> Result<String> {
        let segments = path
            .iter()
            .map(|segment| segment.to_str().ok_or("Image paths must be valid UTF-8."));
        Ok(segments
            .collect::<std::result::Result<Vec<_>, _>>()?
            .join("/"))
    }

    fn collect_resources(
        root: &Path,
        directory: &Path,
        includes: fn(&Path) -> bool,
        paths: &mut Vec<PathBuf>,
    ) -> Result<()> {
        for entry in fs::read_dir(directory)? {
            let entry = entry?;
            let file_type = entry.file_type()?;
            let path = entry.path();
            if file_type.is_dir() {
                collect_resources(root, &path, includes, paths)?;
            } else if file_type.is_file() && includes(&path) {
                paths.push(path.strip_prefix(root)?.to_owned());
            }
        }
        Ok(())
    }

    fn copy_tree(source: &Path, destination: &Path) -> Result<()> {
        fs::create_dir_all(destination)?;
        for entry in fs::read_dir(source)? {
            let entry = entry?;
            let target = destination.join(entry.file_name());
            if entry.file_type()?.is_dir() {
                copy_tree(&entry.path(), &target)?;
            } else {
                fs::copy(entry.path(), target)?;
            }
        }
        Ok(())
    }

    fn cargo_command() -> Command {
        let mut command = Command::new(CARGO);
        let rustc = Path::new(CARGO).with_file_name(format!("rustc{}", env::consts::EXE_SUFFIX));
        if env::var_os("RUSTC").is_none() && rustc.is_file() {
            command.env("RUSTC", rustc);
        }
        command
    }

    fn checked(output: Output, operation: &str) -> Result<String> {
        if output.status.success() {
            Ok(String::from_utf8(output.stdout)?)
        } else {
            Err(format!(
                "{operation} failed:\n{}{}",
                String::from_utf8_lossy(&output.stdout),
                String::from_utf8_lossy(&output.stderr)
            )
            .into())
        }
    }
}
